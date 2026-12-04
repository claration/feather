//
//  Unarchive.m
//  Feather
//
//  Created by samsam on 11/28/26.
//

#import "FEArchive.h"

#include "archive.h"
#include "archive_entry.h"

@implementation FEArchive

+ (instancetype)sharedInstance {
	static FEArchive *sharedInstance = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sharedInstance = [[self alloc] init];
	});
	return sharedInstance;
}

static int fe_copy_data(struct archive *ar, struct archive *aw) {
	int r;
	const void *buff;
	size_t size;
	la_int64_t offset;
	
	for (;;) {
		r = (int)archive_read_data_block(ar, &buff, &size, &offset);
		if (r == ARCHIVE_EOF)
			return ARCHIVE_OK;
		if (r < ARCHIVE_OK)
			return r;
		
		la_ssize_t write_result = archive_write_data_block(aw, buff, size, offset);
		if (write_result < ARCHIVE_OK) {
			return (int)write_result;
		}
	}
}

- (BOOL)extractFileAtURL:(NSURL *)sourceURL 
		toDestinationURL:(NSURL *)destinationURL 
				   error:(NSError **)error {
	
	if (!sourceURL.isFileURL || !destinationURL.isFileURL) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain"
										 code:-1 
									 userInfo:@{NSLocalizedDescriptionKey: @"Invalid file URLs provided."}];
		}
		return NO;
	}
	
	NSString *filePath = sourceURL.path;
	NSString *destPath = destinationURL.path;
	
	if ([filePath.pathExtension.lowercaseString isEqualToString:@"deb"]) {
		return [self extractDebFileAtPath:filePath toPath:destPath error:error];
	} else {
		return [self extractArchiveAtPath:filePath toPath:destPath error:error];
	}
}

- (BOOL)extractArchiveAtPath:(NSString *)archivePath toPath:(NSString *)destPath error:(NSError **)error {
	struct archive *a = archive_read_new();
	archive_read_support_format_all(a);
	archive_read_support_filter_all(a);
	
	struct archive *ext = archive_write_disk_new();
	int flags =
	  ARCHIVE_EXTRACT_TIME
	| ARCHIVE_EXTRACT_PERM
	| ARCHIVE_EXTRACT_ACL
	| ARCHIVE_EXTRACT_FFLAGS;
	
	archive_write_disk_set_options(ext, flags);
	archive_write_disk_set_standard_lookup(ext);
	
	if (archive_read_open_filename(a, archivePath.fileSystemRepresentation, 10240) != ARCHIVE_OK) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" code:-2 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:archive_error_string(a)]}];
		}
		archive_read_free(a);
		archive_write_free(ext);
		return NO;
	}
	
	BOOL success = YES;
	struct archive_entry *entry;
	
	while (archive_read_next_header(a, &entry) == ARCHIVE_OK) {
		const char *currentFileName = archive_entry_pathname(entry);
		if (!currentFileName) continue;
		
		NSString *currentFile = [NSString stringWithUTF8String:currentFileName];
		NSString *fullOutputPath = [destPath stringByAppendingPathComponent:currentFile];
		archive_entry_set_pathname(entry, fullOutputPath.fileSystemRepresentation);
		
		int r = archive_write_header(ext, entry);
		if (r < ARCHIVE_OK) {
		} else if (archive_entry_size(entry) > 0) {
			r = fe_copy_data(a, ext);
			if (r < ARCHIVE_OK) {
				success = NO;
				break;
			}
		}
		archive_write_finish_entry(ext);
	}
	
	archive_read_close(a);
	archive_read_free(a);
	archive_write_close(ext);
	archive_write_free(ext);
	
	return success;
}

- (BOOL)extractDebFileAtPath:(NSString *)debPath toPath:(NSString *)destPath error:(NSError **)error {
	struct archive *a = archive_read_new();
	archive_read_support_format_all(a);
	archive_read_support_filter_all(a);
	
	if (archive_read_open_filename(a, debPath.fileSystemRepresentation, 10240) != ARCHIVE_OK) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" code:-3 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:archive_error_string(a)]}];
		}
		archive_read_free(a);
		return NO;
	}
	
	BOOL foundDataTar = NO;
	struct archive_entry *entry;
	
	while (archive_read_next_header(a, &entry) == ARCHIVE_OK) {
		const char *name = archive_entry_pathname(entry);
		if (name && strncmp(name, "data.tar", 8) == 0) {
			foundDataTar = YES;
			
			NSString *tempTarPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithUTF8String:name]];
			
			FILE *f = fopen(tempTarPath.fileSystemRepresentation, "wb");
			if (f) {
				const void *buff;
				size_t size;
				la_int64_t offset;
				int r;
				while ((r = archive_read_data_block(a, &buff, &size, &offset)) == ARCHIVE_OK) {
					fwrite(buff, 1, size, f);
				}
				fclose(f);
				
				[self extractArchiveAtPath:tempTarPath toPath:destPath error:nil];
				[[NSFileManager defaultManager] removeItemAtPath:tempTarPath error:nil];
			}
			break;
		}
	}
	
	archive_read_close(a);
	archive_read_free(a);
	
	if (!foundDataTar && error) {
		*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" code:-4 userInfo:@{NSLocalizedDescriptionKey: @"Could not find data.tar inside the .deb package."}];
		return NO;
	}
	
	return foundDataTar;
}

- (BOOL)createZipArchiveFromURL:(NSURL *)sourceURL 
			   toDestinationURL:(NSURL *)destinationURL 
						  error:(NSError **)error {
	
	if (!sourceURL.isFileURL || !destinationURL.isFileURL) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" code:-5 userInfo:@{NSLocalizedDescriptionKey: @"Invalid file URLs provided for archiving."}];
		}
		return NO;
	}
	
	NSString *sourcePath = sourceURL.path;
	NSString *destPath = destinationURL.path;
	
	struct archive *a = archive_write_new();
	archive_write_set_format_zip(a);
	if (archive_write_open_filename(a, destPath.fileSystemRepresentation) != ARCHIVE_OK) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" code:-6 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:archive_error_string(a)]}];
		}
		archive_write_free(a);
		return NO;
	}
	
	struct archive *disk = archive_read_disk_new();
	archive_read_disk_set_standard_lookup(disk);
	
	if (archive_read_disk_open(disk, sourcePath.fileSystemRepresentation) != ARCHIVE_OK) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" code:-7 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:archive_error_string(disk)]}];
		}
		archive_read_free(disk);
		archive_write_free(a);
		return NO;
	}
	
	struct archive_entry *entry = archive_entry_new();
	BOOL success = YES;
	
	while (archive_read_next_header2(disk, entry) == ARCHIVE_OK) {
		if (archive_write_header(a, entry) < ARCHIVE_OK) {
			continue;
		}
		
		const char *path = archive_entry_sourcepath(entry);
		if (path) {
			int fd = open(path, O_RDONLY);
			if (fd >= 0) {
				char buff[8192];
				ssize_t len;
				while ((len = read(fd, buff, sizeof(buff))) > 0) {
					archive_write_data(a, buff, (size_t)len);
				}
				close(fd);
			}
		}
		archive_write_finish_entry(a);
	}
	
	archive_entry_free(entry);
	archive_read_free(disk);
	archive_write_close(a);
	archive_write_free(a);
	
	return success;
}

@end
