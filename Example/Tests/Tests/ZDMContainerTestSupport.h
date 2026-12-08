#import <XCTest/XCTest.h>
#import <ZDMediator/ZDMediator.h>
#import <ZDMediator/ZDMContainer.h>
#import <ZDMediator/ZDMProxy.h>

// 隔离测试只通过公开协议观测行为，不读取容器内部字典。
@protocol ZDMScopedProbe <ZDMCommonProtocol>

- (NSString *)marker;
- (void)receive;

@optional

- (BOOL)emptyFlag;
- (NSRange)emptyRange;

@end

@protocol ZDMScopedAlias <ZDMScopedProbe>

@end

@protocol ZDMScopedOther <ZDMScopedProbe>

@end

@interface ZDMScopedTestService : NSObject <ZDMScopedProbe, ZDMScopedAlias, ZDMScopedOther>

@property (nonatomic, copy) NSString *marker;
@property (nonatomic, copy) dispatch_block_t onEvent;
@property (nonatomic, copy) dispatch_block_t onDispose;
@property (nonatomic, copy) dispatch_block_t onSetup;
+ (NSString *)zdmScopedClassMarker;

@end

@interface ZDMScopedSecondService : ZDMScopedTestService

@end

@interface ZDMScopedThirdService : ZDMScopedTestService

@end

@interface ZDMScopedFourthService : ZDMScopedTestService

@end
