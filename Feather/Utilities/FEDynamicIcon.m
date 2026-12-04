//
//  FRIconGenerator.m
//  TestUIKitObjC
//

#import "FEDynamicIcon.h"

@import ObjectiveC;
@import UniformTypeIdentifiers;
@import BackgroundAssets;

#define PrivClass(name) ((Class)objc_lookUpClass(#name))

@interface IFColor : NSObject
- (instancetype)initWithRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha;
- (instancetype)initWithCGColor:(CGColorRef)color;
@end

@interface ISImage : NSObject
+ (instancetype)imageWithContentsOfURL:(NSURL *)url;
@end

@interface ISImageDescriptor : NSObject
@property (nonatomic, assign, readwrite) NSInteger appearance;
@property (nonatomic, assign, readwrite) NSInteger appearanceVariant NS_AVAILABLE_IOS(18_0);
@property (nonatomic, assign, readwrite) NSInteger specialIconOptions NS_AVAILABLE_IOS(18_0);
@property (nonatomic, assign, readwrite) BOOL drawBorder;
@property (atomic, assign, readwrite) BOOL ignoreCache;
@property (nonatomic, assign) CGFloat scale;
@property (nonatomic, strong, readwrite) IFColor *tintColor;
@property (nonatomic, assign, readwrite) NSUInteger variantOptions;
+ (instancetype)imageDescriptorNamed:(NSString *)name;
@end

@interface ISIcon : NSObject
- (CGImageRef)CGImageForImageDescriptor:(ISImageDescriptor *)imageDescriptor;
@end

@interface ISImageBagIcon : ISIcon
- (instancetype)initWithImages:(NSArray<ISImage *> *)images;
@end

@implementation FEDynamicIcon

static CGColorRef FRCreateCGColorFromArchive(void) {
	NSData *data = [NSUserDefaults.standardUserDefaults dataForKey:@"Feather.userTintColor"];
	if (!data) return UIColor.systemGreenColor.CGColor;
	
	NSError *error = nil;
	UIColor *color = [NSKeyedUnarchiver unarchivedObjectOfClass:UIColor.class fromData:data error:&error];
	if (error || !color) return UIColor.systemGreenColor.CGColor;
	
	return color.CGColor;
}

+ (UIImage * _Nullable)generateIconFromURL:(NSURL *)url {
	Class ISImageDescriptorClass = PrivClass(ISImageDescriptor);
	if (!ISImageDescriptorClass) return nil;
	
	ISImageDescriptor *descriptor = [ISImageDescriptorClass imageDescriptorNamed:@"com.apple.IconServices.ImageDescriptor.TableUIName"];
	descriptor.drawBorder = YES;
	descriptor.ignoreCache = YES;
	descriptor.scale = UIScreen.mainScreen.scale;
	descriptor.variantOptions = 0;
	
	// Set custom Tint Color from NSUserDefaults archived UIColor data
	CGColorRef customCGColor = FRCreateCGColorFromArchive();
	descriptor.tintColor = [[PrivClass(IFColor) alloc] initWithCGColor:customCGColor];
	
	// Read NSUserDefaults Configuration
	NSInteger style = [NSUserDefaults.standardUserDefaults integerForKey:@"Feather.userInterfaceStyle"];
	NSInteger variant = [NSUserDefaults.standardUserDefaults integerForKey:@"Feather.shouldTintIcons"];
	NSInteger lightDark = [NSUserDefaults.standardUserDefaults integerForKey:@"Feather.shouldChangeIconsBasedOffStyle"];
	
	// Resolve "system / unspecified" dynamically
	if (style == UIUserInterfaceStyleUnspecified) {
		style = UIScreen.mainScreen.traitCollection.userInterfaceStyle;
	}
	
	// IconServices: 0 = light, 1 = dark
	descriptor.appearance = 0;
	if (lightDark == 1) {
		descriptor.appearance = (style == UIUserInterfaceStyleDark) ? 1 : 0;
	}
	
	if (@available(iOS 18.0, *)) {
		// 0 = normal, 2 = tinted mode, 3 = liquid glass (gray scale)
		if (@available(iOS 18.2, *)) {
			descriptor.appearanceVariant = (variant == 0) ? 0 : 2;
		} else {
			descriptor.appearanceVariant = (variant == 0) ? 0 : 2;
		}
		
		descriptor.specialIconOptions = 2;
	}
	
	Class ISImageClass = PrivClass(ISImage);
	Class ISImageBagIconClass = PrivClass(ISImageBagIcon);
	if (!ISImageClass || !ISImageBagIconClass) return nil;
	
	ISImage *image = (id)[ISImageClass imageWithContentsOfURL:url];
	if (!image) return nil;
	
	ISIcon *icon = [[ISImageBagIconClass alloc] initWithImages:@[image]];
	CGImageRef imageRef = [icon CGImageForImageDescriptor:descriptor];
	if (!imageRef) return nil;
	
	return [UIImage imageWithCGImage:imageRef];
}

@end
