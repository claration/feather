//
//  UISheetPresentationControllerDetent.h
//  Feather
//
//  Created by samsam on 12/12/26.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface UISheetPresentationControllerDetent (Private)

+ (UISheetPresentationControllerDetent *)_detentWithIdentifier:(NSString *)identifier constant:(CGFloat)constant;

@end

NS_ASSUME_NONNULL_END
