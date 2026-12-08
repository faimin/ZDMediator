#import <XCTest/XCTest.h>
#import <QuartzCore/QuartzCore.h>
#import <ZDMediator/ZDMInvocation.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
typedef UIEdgeInsets ZDMTestEdgeInsets;
#else
#import <AppKit/AppKit.h>
typedef NSEdgeInsets ZDMTestEdgeInsets;
#endif

// 没有被 ZDMInvocation 特殊处理的结构体：小的按字节搬运，超过 256 字节则忽略该参数。
struct ZDMSmallStruct {
    int a, b, c;
};

struct ZDMHugeStruct {
    char bytes[300];
};

@interface ZDMInvocationTarget : NSObject

@property (nonatomic, copy) NSString *log;
+ (NSString *)classPing;
- (NSString *)integers:(bool)b
                  char:(char)c
                 uchar:(unsigned char)uc
                 short:(short)s
                ushort:(unsigned short)us
                   int:(int)i
                  uint:(unsigned)u
                  long:(long)l
                 ulong:(unsigned long)ul;
- (NSString *)floats:(float)f
              double:(double)d
            longLong:(long long)ll
           ulongLong:(unsigned long long)ull;
- (NSString *)pointers:(const char *)cstr
               pointer:(void *)p
              selector:(SEL)sel
                 klass:(Class)cls
                object:(id)obj;
- (NSString *)geometry:(CGPoint)p
                  size:(CGSize)s
                  rect:(CGRect)r
                vector:(CGVector)v;
- (NSString *)transforms:(CGAffineTransform)affine
                   range:(NSRange)range
                     t3d:(CATransform3D)t3d
                  insets:(ZDMTestEdgeInsets)insets;
#if TARGET_OS_IPHONE
- (NSString *)offset:(UIOffset)offset;
#endif
- (NSString *)small:(struct ZDMSmallStruct)value;
- (NSString *)huge:(struct ZDMHugeStruct)value;
- (NSString *)qualified:(in id)a
                 second:(inout id)b
                  third:(bycopy id)c
                 fourth:(byref id)d
                  fifth:(out NSString **)e;
- (char)retChar;
- (unsigned char)retUChar;
- (short)retShort;
- (unsigned short)retUShort;
- (int)retInt;
- (unsigned int)retUInt;
- (long)retLong;
- (unsigned long)retULong;
- (float)retFloat;
- (double)retDouble;
- (long long)retLongLong;
- (unsigned long long)retULongLong;
- (bool)retBool;
- (Class)retClass;
- (id)retObject;
- (bycopy id)retByCopy;
- (const char *)retCString;
- (CGRect)retRect;
- (struct ZDMSmallStruct)retSmall;
- (void)retVoid;
- (oneway void)retOneway;

@end

@implementation ZDMInvocationTarget

+ (NSString *)classPing {
    return @"class-ping";
}

- (NSString *)integers:(bool)b
                  char:(char)c
                 uchar:(unsigned char)uc
                 short:(short)s
                ushort:(unsigned short)us
                   int:(int)i
                  uint:(unsigned)u
                  long:(long)l
                 ulong:(unsigned long)ul {
    return [NSString stringWithFormat:@"%d|%d|%u|%d|%u|%d|%u|%ld|%lu", b, c, uc, s, us, i, u, l, ul];
}

- (NSString *)floats:(float)f
              double:(double)d
            longLong:(long long)ll
           ulongLong:(unsigned long long)ull {
    return [NSString stringWithFormat:@"%.2f|%.2f|%lld|%llu", f, d, ll, ull];
}

- (NSString *)pointers:(const char *)cstr
               pointer:(void *)p
              selector:(SEL)sel
                 klass:(Class)cls
                object:(id)obj {
    return [NSString stringWithFormat:@"%s|%d|%@|%@|%@", cstr, p == (void *)0x10, NSStringFromSelector(sel), NSStringFromClass(cls), obj];
}

- (NSString *)geometry:(CGPoint)p
                  size:(CGSize)s
                  rect:(CGRect)r
                vector:(CGVector)v {
    return [NSString stringWithFormat:@"%.0f,%.0f|%.0f,%.0f|%.0f,%.0f,%.0f,%.0f|%.0f,%.0f", p.x, p.y, s.width, s.height, r.origin.x, r.origin.y, r.size.width, r.size.height, v.dx, v.dy];
}

- (NSString *)transforms:(CGAffineTransform)affine
                   range:(NSRange)range
                     t3d:(CATransform3D)t3d
                  insets:(ZDMTestEdgeInsets)insets {
    return [NSString stringWithFormat:@"%.0f,%.0f|%lu,%lu|%.0f|%.0f,%.0f", affine.a, affine.tx, (unsigned long)range.location, (unsigned long)range.length, t3d.m11 + t3d.m44, insets.top, insets.bottom];
}
#if TARGET_OS_IPHONE
- (NSString *)offset:(UIOffset)offset {
    return [NSString stringWithFormat:@"%.0f,%.0f", offset.horizontal, offset.vertical];
}
#endif
- (NSString *)small:(struct ZDMSmallStruct)value {
    return [NSString stringWithFormat:@"%d,%d,%d", value.a, value.b, value.c];
}

- (NSString *)huge:(struct ZDMHugeStruct)value {
    return @"huge-called";
}

- (NSString *)qualified:(in id)a
                 second:(inout id)b
                  third:(bycopy id)c
                 fourth:(byref id)d
                  fifth:(out NSString **)e {
    return [NSString stringWithFormat:@"%@%@%@%@%d", a, b, c, d, e == NULL];
}

- (char)retChar {
    return -7;
}

- (unsigned char)retUChar {
    return 200;
}

- (short)retShort {
    return -300;
}

- (unsigned short)retUShort {
    return 60000;
}

- (int)retInt {
    return -100000;
}

- (unsigned int)retUInt {
    return 3000000000u;
}

- (long)retLong {
    return -5000000000L;
}

- (unsigned long)retULong {
    return 9000000000UL;
}

- (float)retFloat {
    return 1.5f;
}

- (double)retDouble {
    return 2.25;
}

- (long long)retLongLong {
    return -9000000000LL;
}

- (unsigned long long)retULongLong {
    return 18000000000ULL;
}

- (bool)retBool {
    return true;
}

- (Class)retClass {
    return NSString.class;
}

- (id)retObject {
    return @"object";
}

- (bycopy id)retByCopy {
    return @"bycopy";
}

- (const char *)retCString {
    return "cstring";
}

- (CGRect)retRect {
    return CGRectMake(5, 6, 7, 8);
}

- (struct ZDMSmallStruct)retSmall {
    return (struct ZDMSmallStruct){1, 2, 3};
}

- (void)retVoid {
}

- (oneway void)retOneway {
}

@end

@interface ZDMInvocationTests : XCTestCase

@property (nonatomic, strong) ZDMInvocationTarget *target;

@end

@implementation ZDMInvocationTests

- (void)setUp {
    self.target = [ZDMInvocationTarget new];
}

#pragma mark - Arguments

- (void)testIntegerArgumentsAreMarshalled {
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(integers:char:uchar:short:ushort:int:uint:long:ulong:), 1, 'a', 200, 3, 60000, -100, 4000000000u, -5L, 6UL];
    XCTAssertEqualObjects(result, @"1|97|200|3|60000|-100|4000000000|-5|6");
}

- (void)testFloatingPointAndLongLongArgumentsAreMarshalled {
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(floats:double:longLong:ulongLong:), 1.5, 2.25, -9000000000LL, 18000000000ULL];
    XCTAssertEqualObjects(result, @"1.50|2.25|-9000000000|18000000000");
}

- (void)testPointerSelectorClassAndObjectArgumentsAreMarshalled {
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(pointers:pointer:selector:klass:object:), "hello", (void *)0x10, @selector(description), NSString.class, @"obj"];
    XCTAssertEqualObjects(result, @"hello|1|description|NSString|obj");
}

- (void)testGeometryStructArgumentsAreMarshalled {
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(geometry:size:rect:vector:), CGPointMake(1, 2), CGSizeMake(3, 4), CGRectMake(5, 6, 7, 8), CGVectorMake(9, 10)];
    XCTAssertEqualObjects(result, @"1,2|3,4|5,6,7,8|9,10");
}

- (void)testTransformRangeAndInsetsArgumentsAreMarshalled {
    CGAffineTransform affine = CGAffineTransformMake(2, 0, 0, 1, 30, 0);
    CATransform3D t3d = CATransform3DIdentity;
    ZDMTestEdgeInsets insets = {11, 0, 12, 0};
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(transforms:range:t3d:insets:), affine, NSMakeRange(3, 4), t3d, insets];
    XCTAssertEqualObjects(result, @"2,30|3,4|2|11,12");
}

#if TARGET_OS_IPHONE
- (void)testUIOffsetArgumentIsMarshalled {
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(offset:), UIOffsetMake(3, 4)];
    XCTAssertEqualObjects(result, @"3,4");
}
#endif

- (void)testUnknownSmallStructIsCopiedByBytes {
    struct ZDMSmallStruct value = {7, 8, 9};
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(small:), value];
    XCTAssertEqualObjects(result, @"7,8,9");
}

- (void)testOversizedStructArgumentIsIgnoredWithoutCrashing {
    struct ZDMHugeStruct value = {{0}};
    id result = nil;
    @try {
        result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(huge:), value];
    } @catch (NSException *exception) {
        XCTFail(@"超大结构体参数不应抛出异常: %@", exception);
    }
    XCTAssertEqualObjects(result, @"huge-called");
}

- (void)testTypeQualifiersOnArgumentsAreStripped {
    NSString *out = nil;
    id result = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(qualified:second:third:fourth:fifth:), @"a", @"b", @"c", @"d", &out];
    XCTAssertEqualObjects(result, @"abcd0");
}

#pragma mark - Return values

- (void)testScalarReturnValuesAreBoxed {
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retChar)], @(-7));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retUChar)], @(200));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retShort)], @(-300));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retUShort)], @(60000));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retInt)], @(-100000));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retUInt)], @(3000000000u));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retLong)], @(-5000000000L));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retULong)], @(9000000000UL));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retFloat)], @(1.5f));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retDouble)], @(2.25));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retLongLong)], @(-9000000000LL));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retULongLong)], @(18000000000ULL));
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retBool)], @YES);
}

- (void)testObjectAndClassReturnValuesArePassedThrough {
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retObject)], @"object");
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retByCopy)], @"bycopy");
    XCTAssertEqual([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retClass)], NSString.class);
}

- (void)testStructAndCStringReturnValuesAreWrappedInNSValue {
    NSValue *rect = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retRect)];
    XCTAssertTrue([rect isKindOfClass:NSValue.class]);
    CGRect value;
    [rect getValue:&value size:sizeof(value)];
    XCTAssertTrue(CGRectEqualToRect(value, CGRectMake(5, 6, 7, 8)));
    NSValue *small = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retSmall)];
    struct ZDMSmallStruct smallValue;
    [small getValue:&smallValue size:sizeof(smallValue)];
    XCTAssertEqual(smallValue.c, 3);
    NSValue *cstring = [ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retCString)];
    XCTAssertTrue([cstring isKindOfClass:NSValue.class]);
}

- (void)testVoidReturnsProduceNil {
    XCTAssertNil([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retVoid)]);
    XCTAssertNil([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(retOneway)]);
}

#pragma mark - Dispatch targets

- (void)testClassSelectorIsInvokedOnTheTargetsClass {
    XCTAssertEqualObjects([ZDMInvocation target:self.target invokeSelectorWithArgs:@selector(classPing)], @"class-ping");
}

- (void)testUnrecognizedSelectorReturnsNil {
    XCTAssertNil([ZDMInvocation target:self.target invokeSelectorWithArgs:NSSelectorFromString(@"zdm_neverImplemented")]);
}

@end
