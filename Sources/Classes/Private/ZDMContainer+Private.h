#import "ZDMContainer.h"
#import "ZDMServiceBox.h"
#import "ZDMServiceItem.h"
#import "ZDMProxy.h"

NS_ASSUME_NONNULL_BEGIN

// 容器之间只共享这些协作接口；注册表和实例缓存由各容器自己持有。
@interface ZDMContainer ()

@property (nonatomic, strong, readwrite, nullable) ZDMContext *context;

/// 线程策略：独立容器只允许主线程；App 默认容器沿用旧 API，可在任意线程使用。
- (BOOL)zdm_checkThread;
- (NSArray *)zdm_initializedTargets;
- (id _Nullable)zdm_instanceForClass:(Class)cls;
- (BOOL)zdm_beginActivity;
- (void)zdm_endActivity;
- (BOOL)zdm_canDeliver;
/// 服务方法可从其他线程调用；代理只读失效标志，不访问主线程注册表。
- (BOOL)zdm_acceptsProxyCalls;

@end

@interface ZDMProxy (Container)

- (instancetype)initWithTarget:(id)target container:(ZDMContainer *)container protocol:(Protocol * _Nullable)protocol;

@end

NS_ASSUME_NONNULL_END
