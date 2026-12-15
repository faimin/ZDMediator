#import "ZDMBroadcastProxy.h"

NS_ASSUME_NONNULL_BEGIN

/// 广播和作用域服务代理在没有目标时仍需按真实签名构造返回值。
FOUNDATION_EXTERN NSMethodSignature * _Nullable ZDMProtocolSignature(Protocol *protocol, SEL selector);

/// 容器各自维护广播快照和投递状态。独立容器用活动计数延后清理，App 默认容器可持续投递。
@protocol ZDMBroadcastProviding <NSObject>

- (NSArray *)zdm_initializedTargets;
/// 旧广播遇到类目标时保留按需创建实例的行为。
- (id _Nullable)zdm_instanceForClass:(Class)cls;
- (BOOL)zdm_beginActivity;
- (void)zdm_endActivity;
- (BOOL)zdm_canDeliver;

@end

@interface ZDMBroadcastProxy (Container)

/// 代理弱引用所属容器，协议签名单独保存以支持失效后的安全空调用。
- (instancetype)initWithContainer:(id<ZDMBroadcastProviding>)container protocol:(Protocol * _Nullable)protocol;

@end

NS_ASSUME_NONNULL_END
