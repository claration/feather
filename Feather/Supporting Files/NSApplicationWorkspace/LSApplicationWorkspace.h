//
//  LSApplicationWorkspace.h
//  Feather
//
//  Created by samsam on 11/29/26.
//


#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LSApplicationWorkspace: NSObject

+ (instancetype)defaultWorkspace;

- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;

- (nullable NSProgress *)installProgressForBundleID:(NSString *)bundleID 
									makeSynchronous:(BOOL)synchronous;

@end

NS_ASSUME_NONNULL_END
