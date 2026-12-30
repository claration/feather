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

static NSError *fe_archive_error(struct archive *archive, NSString *fallback) {
	const char *message = archive_error_string(archive);
	NSString *reason = message ? [NSString stringWithUTF8String:message] : nil;
	
	return [NSError errorWithDomain:@"FEArchiveErrorDomain" 
							   code:-2 
						   userInfo:@{NSLocalizedDescriptionKey: reason ?: fallback}];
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

- (NSArray<NSURL *> *)extractTweaksAtURL:(NSURL *)sourceURL
						toDestinationURL:(NSURL *)destinationURL
								   error:(NSError **)error {
	if (![self extractFileAtURL:sourceURL toDestinationURL:destinationURL error:error]) return nil;

	NSMutableArray<NSURL *> *tweaks = [NSMutableArray array];
	NSArray *paths = @[@"Frameworks", @"MobileSubstrate/DynamicLibraries", @"Application Support"];
	for (NSString *library in @[@"Library", @"var/jb/Library"]) {
		NSURL *root = [destinationURL URLByAppendingPathComponent:library];
		for (NSString *path in paths) {
			BOOL applicationSupport = [path isEqualToString:@"Application Support"];
			NSURL *directory = [root URLByAppendingPathComponent:path];
			NSDirectoryEnumerator *entries = [NSFileManager.defaultManager
				enumeratorAtURL:directory
				includingPropertiesForKeys:@[NSURLFileResourceTypeKey]
				options:NSDirectoryEnumerationSkipsHiddenFiles
				errorHandler:nil];

			for (NSURL *url in entries) {
				NSURLFileResourceType kind;
				if (![url getResourceValue:&kind forKey:NSURLFileResourceTypeKey error:nil]) continue;
				BOOL bundle = applicationSupport && [url.pathExtension isEqualToString:@"bundle"];
				if ([kind isEqualToString:NSURLFileResourceTypeDirectory] && (bundle || [url.pathExtension isEqualToString:@"framework"])) {
					[tweaks addObject:url];
					[entries skipDescendants];
				} else if ([url.pathExtension isEqualToString:@"dylib"] && [kind isEqualToString:NSURLFileResourceTypeRegular]) {
					[tweaks addObject:url];
				}
			}
		}
	}

	if (!tweaks.count) {
		NSString *reason = [NSString stringWithFormat:@"No dylibs, frameworks or bundles found in %@.", sourceURL.lastPathComponent];
		if (error) *error = [NSError errorWithDomain:@"FEArchiveErrorDomain" code:-4 userInfo:@{NSLocalizedDescriptionKey: reason}];
		return nil;
	}
	return [tweaks sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"path" ascending:YES]]];
}

- (BOOL)extractArchiveAtPath:(NSString *)archivePath toPath:(NSString *)destPath error:(NSError **)error {
	if (![NSFileManager.defaultManager createDirectoryAtPath:destPath 
								 withIntermediateDirectories:YES 
												  attributes:nil 
													   error:error]) 
		return NO;
	
	char resolved[PATH_MAX];
	
	if (!realpath(destPath.fileSystemRepresentation, resolved)) {
		if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
		return NO;
	}
	
	NSString *root = [NSString stringWithUTF8String:resolved];
	struct archive *a = archive_read_new();
	archive_read_support_format_all(a);
	archive_read_support_filter_all(a);
	
	int flags = ARCHIVE_EXTRACT_TIME 
	| ARCHIVE_EXTRACT_PERM 
	| ARCHIVE_EXTRACT_SECURE_SYMLINKS 
	| ARCHIVE_EXTRACT_SECURE_NODOTDOT;
	
	// objc is so ugly what the fuck
	struct archive_entry *entry;
	int status = archive_read_open_filename(a, archivePath.fileSystemRepresentation, 10240);
	while (status == ARCHIVE_OK && (status = archive_read_next_header(a, &entry)) == ARCHIVE_OK) {
		const char *name = archive_entry_pathname(entry);
		NSString *path = name ? [NSString stringWithUTF8String:name] : nil;
		if (!path.length || path.isAbsolutePath || [path.pathComponents containsObject:@".."]) {
			status = ARCHIVE_FATAL;
			break;
		}

		if (archive_entry_hardlink(entry)) continue;
		mode_t type = archive_entry_filetype(entry);
		if (type == AE_IFLNK) {
			const char *target = archive_entry_symlink(entry);
			NSString *link = target ? [NSString stringWithUTF8String:target] : nil;
			if (!link.length || link.isAbsolutePath || [link.pathComponents containsObject:@".."]) continue;
		} else if (type != AE_IFDIR && type != AE_IFREG) {
			continue;
		}

		NSString *output = [root stringByAppendingPathComponent:path];
		archive_entry_set_pathname(entry, output.fileSystemRepresentation);
		status = archive_read_extract(a, entry, flags);
	}

	if (status != ARCHIVE_EOF && error) {
		*error = fe_archive_error(a, @"Could not extract the archive.");
	}
	
	archive_read_free(a);
	return status == ARCHIVE_EOF;
}

- (BOOL)extractDebFileAtPath:(NSString *)debPath toPath:(NSString *)destPath error:(NSError **)error {
	struct archive *a = archive_read_new();
	archive_read_support_format_ar(a);
	
	if (archive_read_open_filename(a, debPath.fileSystemRepresentation, 10240) != ARCHIVE_OK) {
		if (error) *error = fe_archive_error(a, @"Could not open the Debian package.");
		archive_read_free(a);
		return NO;
	}

	BOOL success = NO;
	struct archive_entry *entry;
	while (archive_read_next_header(a, &entry) == ARCHIVE_OK) {
		const char *name = archive_entry_pathname(entry);
		if (!name || (strcmp(name, "data.tar") && strncmp(name, "data.tar.", 9))) continue;

		NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
		int fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL, 0600);
		if (fd < 0) {
			if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain 
													code:errno 
												userInfo:nil];
			archive_read_free(a);
			return NO;
		}

		int result = archive_read_data_into_fd(a, fd);
		close(fd);
		if (result == ARCHIVE_OK) {
			success = [self extractArchiveAtPath:path toPath:destPath error:error];
		} else if (error) {
			*error = fe_archive_error(a, @"Could not read data.tar from the Debian package.");
		}
		
		[[NSFileManager defaultManager] removeItemAtPath:path error:nil];
		archive_read_free(a);
		return success;
	}

	if (error) *error = fe_archive_error(a, @"Could not find data.tar inside the Debian package.");
	archive_read_free(a);
	return NO;
}

- (BOOL)createZipArchiveFromURL:(NSURL *)sourceURL 
			   toDestinationURL:(NSURL *)destinationURL 
						  error:(NSError **)error {
	
	if (!sourceURL.isFileURL || !destinationURL.isFileURL) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" 
										 code:-5 
									 userInfo:@{NSLocalizedDescriptionKey: @"Invalid file URLs provided for archiving."}];
		}
		return NO;
	}
	
	NSString *sourcePath = sourceURL.path;
	NSString *destPath = destinationURL.path;
	
	struct archive *a = archive_write_new();
	archive_write_set_format_zip(a);
	if (archive_write_open_filename(a, destPath.fileSystemRepresentation) != ARCHIVE_OK) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" 
										 code:-6 
									 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:archive_error_string(a)]}];
		}
		archive_write_free(a);
		return NO;
	}
	
	struct archive *disk = archive_read_disk_new();
	archive_read_disk_set_standard_lookup(disk);
	
	if (archive_read_disk_open(disk, sourcePath.fileSystemRepresentation) != ARCHIVE_OK) {
		if (error) {
			*error = [NSError errorWithDomain:@"FEArchiveErrorDomain" 
										 code:-7 
									 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:archive_error_string(disk)]}];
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
