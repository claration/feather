//
//  Unarchive.h
//  Feather
//
//  Created by samsam on 11/28/26.
//

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

@interface FEArchive: NSObject

+ (instancetype)sharedInstance;

- (BOOL)extractFileAtURL:(NSURL *)sourceURL 
		toDestinationURL:(NSURL *)destinationURL 
				   error:(NSError **)error;

- (BOOL)createZipArchiveFromURL:(NSURL *)sourceURL 
			   toDestinationURL:(NSURL *)destinationURL 
						  error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
