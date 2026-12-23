#import "KZGif.h"
#import <ImageIO/ImageIO.h>

NSArray<UIImage *> *KZGifImagesFromData(NSData *data, NSUInteger maxFrames) {
    NSMutableArray<UIImage *> *out = [NSMutableArray array];
    if (!data.length || maxFrames == 0) return out;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return out;
    size_t count = CGImageSourceGetCount(src);
    if (count > maxFrames) count = maxFrames;
    for (size_t i = 0; i < count; i++) {
        @autoreleasepool {
            CGImageRef cg = CGImageSourceCreateImageAtIndex(src, i, NULL);
            if (!cg) continue;
            UIImage *img = [UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
            if (img) [out addObject:img];
        }
    }
    CFRelease(src);
    return out;
}
