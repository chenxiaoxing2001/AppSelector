#import <Cocoa/Cocoa.h>

static NSData *RenderIconPNG(NSInteger pixelSize) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:pixelSize
                      pixelsHigh:pixelSize
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace
                     bytesPerRow:0
                    bitsPerPixel:0];
    rep.size = NSMakeSize(pixelSize, pixelSize);

    NSGraphicsContext *nsCtx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:nsCtx];

    CGFloat size = (CGFloat)pixelSize;
    CGContextRef ctx = nsCtx.CGContext;
    if (ctx) {
        CGFloat pad = size * 0.08;
        CGRect bgRect = CGRectMake(pad, pad, size - pad * 2, size - pad * 2);
        CGFloat corner = bgRect.size.width * 0.225;
        CGPathRef bgPath = CGPathCreateWithRoundedRect(bgRect, corner, corner, NULL);

        CGContextSaveGState(ctx);
        CGContextAddPath(ctx, bgPath);
        CGContextClip(ctx);

        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {
            0.10, 0.15, 0.29, 1.0,
            0.16, 0.29, 0.54, 1.0,
            0.25, 0.46, 0.74, 1.0
        };
        CGFloat locs[] = {0.0, 0.55, 1.0};
        CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 3);
        if (grad) {
            CGContextDrawLinearGradient(ctx, grad,
                                        CGPointMake(CGRectGetMinX(bgRect), CGRectGetMaxY(bgRect)),
                                        CGPointMake(CGRectGetMaxX(bgRect), CGRectGetMinY(bgRect)),
                                        0);
            CGGradientRelease(grad);
        }
        CGColorSpaceRelease(cs);
        CGContextRestoreGState(ctx);

        CGContextSaveGState(ctx);
        CGContextAddPath(ctx, bgPath);
        CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 0.24);
        CGContextSetLineWidth(ctx, MAX(1.0, size * 0.012));
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);
        CGPathRelease(bgPath);

        CGPoint center = CGPointMake(size / 2.0, size / 2.0);
        CGFloat ringRadius = size * 0.27;

        CGContextSaveGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 0.30);
        CGContextSetLineWidth(ctx, MAX(1.5, size * 0.025));
        CGContextAddArc(ctx, center.x, center.y, ringRadius, 0, M_PI * 2.0, 0);
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);

        CGFloat dotColors[5][4] = {
            {0.38, 0.78, 1.00, 1.0},
            {0.45, 0.90, 0.68, 1.0},
            {1.00, 0.76, 0.35, 1.0},
            {1.00, 0.48, 0.58, 1.0},
            {0.74, 0.56, 1.00, 1.0}
        };

        CGFloat dotRadius = size * 0.068;
        for (int i = 0; i < 5; i++) {
            CGFloat angle = M_PI / 2.0 - (CGFloat)i * (2.0 * M_PI / 5.0);
            CGFloat cx = center.x + cos(angle) * ringRadius;
            CGFloat cy = center.y + sin(angle) * ringRadius;
            CGRect dotRect = CGRectMake(cx - dotRadius, cy - dotRadius, dotRadius * 2.0, dotRadius * 2.0);

            CGContextSaveGState(ctx);
            CGContextSetShadowWithColor(ctx, CGSizeMake(0, -size * 0.01), size * 0.025, CGColorGetConstantColor(kCGColorBlack));
            CGContextSetRGBFillColor(ctx, dotColors[i][0], dotColors[i][1], dotColors[i][2], dotColors[i][3]);
            CGContextFillEllipseInRect(ctx, dotRect);
            CGContextRestoreGState(ctx);

            CGContextSaveGState(ctx);
            CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 0.78);
            CGContextSetLineWidth(ctx, MAX(1.0, size * 0.008));
            CGContextStrokeEllipseInRect(ctx, dotRect);
            CGContextRestoreGState(ctx);
        }

        CGFloat hubRadius = size * 0.095;
        CGRect hubRect = CGRectMake(center.x - hubRadius, center.y - hubRadius, hubRadius * 2.0, hubRadius * 2.0);
        CGContextSaveGState(ctx);
        CGContextSetRGBFillColor(ctx, 1, 1, 1, 0.96);
        CGContextFillEllipseInRect(ctx, hubRect);
        CGContextRestoreGState(ctx);

        CGFloat holeRadius = size * 0.038;
        CGRect holeRect = CGRectMake(center.x - holeRadius, center.y - holeRadius, holeRadius * 2.0, holeRadius * 2.0);
        CGContextSaveGState(ctx);
        CGContextSetRGBFillColor(ctx, 0.16, 0.29, 0.54, 1.0);
        CGContextFillEllipseInRect(ctx, holeRect);
        CGContextRestoreGState(ctx);
    }

    [NSGraphicsContext restoreGraphicsState];
    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

static void AppendUInt32BE(NSMutableData *data, uint32_t value) {
    uint32_t be = CFSwapInt32HostToBig(value);
    [data appendBytes:&be length:4];
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        if (argc < 2) return 1;
        NSString *icnsPath = [NSString stringWithUTF8String:argv[1]];
        NSString *parentDir = [icnsPath stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:parentDir withIntermediateDirectories:YES attributes:nil error:nil];

        // Apple ICNS PNG chunk types
        NSArray<NSArray *> *chunks = @[
            @[@"icp4", @16],
            @[@"icp5", @32],
            @[@"ic11", @32],
            @[@"icp6", @64],
            @[@"ic12", @64],
            @[@"ic07", @128],
            @[@"ic13", @256],
            @[@"ic08", @256],
            @[@"ic14", @512],
            @[@"ic09", @512],
            @[@"ic10", @1024]
        ];

        NSMutableData *body = [NSMutableData data];
        for (NSArray *entry in chunks) {
            NSString *typeStr = entry[0];
            NSInteger px = [entry[1] integerValue];
            NSData *png = RenderIconPNG(px);
            if (png.length == 0) continue;

            const char *fourCC = [typeStr UTF8String];
            [body appendBytes:fourCC length:4];
            AppendUInt32BE(body, (uint32_t)(8 + png.length));
            [body appendData:png];
        }

        NSMutableData *icns = [NSMutableData data];
        [icns appendBytes:"icns" length:4];
        AppendUInt32BE(icns, (uint32_t)(8 + body.length));
        [icns appendData:body];

        [icns writeToFile:icnsPath atomically:YES];
    }
    return 0;
}
