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
				   error:(NSError **)error NS_SWIFT_NAME(extract(_:to:));

- (nullable NSArray<NSURL *> *)extractTweaksAtURL:(NSURL *)sourceURL
								toDestinationURL:(NSURL *)destinationURL
										   error:(NSError **)error NS_SWIFT_NAME(extractTweaks(_:to:));

- (BOOL)createZipArchiveFromURL:(NSURL *)sourceURL 
			   toDestinationURL:(NSURL *)destinationURL 
						  error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
