#include "csign/appinfo.hpp"

#include <algorithm>
#include <cstring>

#include <zlib.h>

namespace csign {

namespace {

const uint8_t SIGNATURE[8] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};

uint32_t be32(const uint8_t* p) { 
	return uint32_t(p[0]) << 24 | p[1] << 16 | p[2] << 8 | p[3]; 
}

void putChunk(Bytes& out, const char* type, const uint8_t* data, size_t len) {
	auto put32 = [&](uint32_t v) { for (int i = 3; i >= 0; i--) out.push_back(uint8_t(v >> 8 * i)); };
	put32((uint32_t)len);
	size_t start = out.size();
	out.insert(out.end(), type, type + 4);
	out.insert(out.end(), data, data + len);
	put32((uint32_t)::crc32(0, out.data() + start, (uInt)(out.size() - start)));
}

int paeth(int a, int b, int c) {
	int p = a + b - c, pa = abs(p - a), pb = abs(p - b), pc = abs(p - c);
	return pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
}

}  // namespace

bool pngSize(const Bytes& png, uint32_t& w, uint32_t& h) {
	if (png.size() < 8 || memcmp(png.data(), SIGNATURE, 8)) return false;
	size_t p = 8;
	while (p + 8 <= png.size()) {
		uint32_t len = be32(&png[p]);
		if (!memcmp(&png[p + 4], "IHDR", 4)) {
			if (p + 8 + 8 > png.size()) return false;
			w = be32(&png[p + 8]);
			h = be32(&png[p + 12]);
			return true;
		}
		p += 12 + size_t(len);
	}
	return false;
}

Bytes normalizePng(const Bytes& in) {
	if (in.size() < 8 || memcmp(in.data(), SIGNATURE, 8)) return in;
	
	bool cgbi = false;
	Bytes ihdr, idat;
	for (size_t p = 8; p + 12 <= in.size();) {
		uint32_t len = be32(&in[p]);
		if (p + 12 + size_t(len) > in.size()) return in;
		const uint8_t* d = &in[p + 8];
		if (!memcmp(&in[p + 4], "CgBI", 4)) cgbi = true;
		else if (!memcmp(&in[p + 4], "IHDR", 4)) ihdr.assign(d, d + len);
		else if (!memcmp(&in[p + 4], "IDAT", 4)) idat.insert(idat.end(), d, d + len);
		else if (!memcmp(&in[p + 4], "IEND", 4)) break;
		p += 12 + len;
	}
	if (!cgbi) return in;
	
	// CgBI images are always 8-bit RGBA
	if (ihdr.size() != 13 || ihdr[8] != 8 || ihdr[9] != 6 || ihdr[12] != 0) 
		return in;
	const size_t w = be32(ihdr.data()), h = be32(ihdr.data() + 4), stride = w * 4;
	// The dimensions come from the file and drive the allocations below; real icons are far smaller than this.
	if (!w || !h || w > 8192 || h > 8192 || w * h > (size_t(1) << 24)) 
		return in;
	
	Bytes raw((stride + 1) * h);
	z_stream z{};
	if (inflateInit2(&z, -15) != Z_OK) return in; // CgBI drops the zlib header and checksum
	z.next_in = idat.data();
	z.avail_in = (uInt)idat.size();
	z.next_out = raw.data();
	z.avail_out = (uInt)raw.size();
	int rc = inflate(&z, Z_FINISH);
	inflateEnd(&z);
	if (rc != Z_STREAM_END || z.avail_out != 0) return in;
	
	// Undo the PNG scanline filters.
	Bytes px(stride * h);
	for (size_t y = 0; y < h; y++) {
		const uint8_t* line = &raw[y * (stride + 1) + 1];
		uint8_t* cur = &px[y * stride];
		const uint8_t* prev = y ? &px[(y - 1) * stride] : nullptr;
		uint8_t filter = raw[y * (stride + 1)];
		for (size_t x = 0; x < stride; x++) {
			int a = x >= 4 ? cur[x - 4] : 0, b = prev ? prev[x] : 0, c = prev && x >= 4 ? prev[x - 4] : 0, v = line[x];
			switch (filter) {
				case 0: break;
				case 1: v += a; break;
				case 2: v += b; break;
				case 3: v += (a + b) / 2; break;
				case 4: v += paeth(a, b, c); break;
				default: return in;
			}
			cur[x] = uint8_t(v);
		}
	}
	
	// BGRA with premultiplied alpha -> RGBA, rewritten without filters.
	Bytes img((stride + 1) * h);
	for (size_t y = 0; y < h; y++) {
		uint8_t* dst = &img[y * (stride + 1)];
		dst[0] = 0;
		for (size_t x = 0; x < w; x++) {
			const uint8_t* s = &px[y * stride + x * 4];
			int a = s[3], r = s[2], g = s[1], b = s[0];
			if (a > 0 && a < 255) {
				r = std::min(255, (r * 255 + a / 2) / a);
				g = std::min(255, (g * 255 + a / 2) / a);
				b = std::min(255, (b * 255 + a / 2) / a);
			}
			uint8_t* d = dst + 1 + x * 4;
			d[0] = uint8_t(r); d[1] = uint8_t(g); d[2] = uint8_t(b); d[3] = uint8_t(a);
		}
	}
	uLongf packedSize = compressBound((uLong)img.size());
	Bytes packed(packedSize);
	if (compress2(packed.data(), &packedSize, img.data(), (uLong)img.size(), 6) != Z_OK) return in;
	packed.resize(packedSize);
	
	Bytes out(SIGNATURE, SIGNATURE + 8);
	putChunk(out, "IHDR", ihdr.data(), ihdr.size());
	putChunk(out, "IDAT", packed.data(), packed.size());
	putChunk(out, "IEND", nullptr, 0);
	return out;
}

}  // namespace csign
