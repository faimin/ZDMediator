#import "ZDMContainer.h"
#import "ZDMServiceBox.h"
#import "ZDMServiceItem.h"
#import "ZDMProxy.h"
#import "ZDMBroadcastProxy+Private.h"

NS_ASSUME_NONNULL_BEGIN

@interface ZDMContainer () <ZDMBroadcastProviding>

@property (nonatomic, strong, readwrite, nullable) ZDMContext *context;

/// 作用域容器的注册表和生命周期只由主线程访问。
- (BOOL)zdm_checkThread;
/// 服务方法可从其他线程调用；代理只读失效标志，不访问主线程注册表。
- (BOOL)zdm_acceptsProxyCalls;

@end

@interface ZDMProxy (Container)

- (instancetype)initWithTarget:(id)target container:(ZDMContainer *)container protocol:(Protocol * _Nullable)protocol;

@end

NS_ASSUME_NONNULL_END
