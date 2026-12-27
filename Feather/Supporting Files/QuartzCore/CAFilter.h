//
//  CAFilter.h
//  Feather
//
//  Created by samsam on 12/25/26.
//

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

NS_ASSUME_NONNULL_BEGIN

@interface CAFilter : NSObject <NSCopying, NSMutableCopying, NSCoding>

+ (instancetype)filterWithType:(NSString *)type;
+ (NSArray <NSString *> *)filterTypes;

- (NSArray <NSString *> *)outputKeys;
- (NSArray <NSString *> *)inputKeys;
- (void)setDefaults;

@property(copy) NSString *name;
@property(readonly) NSString *type;

@property(getter=isEnabled) BOOL enabled;

@end

NS_ASSUME_NONNULL_END
