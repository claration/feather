//
//  CAPackage.h
//  Feather
//
//  Created by samsam on 12/25/26.
//

#import <QuartzCore/QuartzCore.h>
#import <Foundation/Foundation.h>

extern NSData *CAEncodeLayerTree(CALayer *rootLayer);
extern NSString *kCAPackageTypeArchive;
extern NSString *kCAPackageTypeCAMLBundle;

NS_ASSUME_NONNULL_BEGIN

@interface CAPackage: NSObject

+ (id)packageWithData:(NSData *)data type:(NSString *)type options:(id)opts error:(NSError **)outError;
+ (id)packageWithContentsOfURL:(NSURL *)url type:(NSString *)type options:(id)opts error:(NSError **)outError;

- (NSArray <NSString *> *)publishedObjectNames;

@property(readonly, getter=isGeometryFlipped) BOOL geometryFlipped;
@property(readonly) CALayer *rootLayer;

@end

NS_ASSUME_NONNULL_END
