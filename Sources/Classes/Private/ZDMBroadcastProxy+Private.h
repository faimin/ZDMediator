#import "ZDMBroadcastProxy.h"
@class ZDMContainer;

NS_ASSUME_NONNULL_BEGIN

/// 广播和作用域服务代理在没有目标时仍需按真实签名构造返回值。
FOUNDATION_EXTERN NSMethodSignature * _Nullable ZDMProtocolSignature(Protocol *protocol, SEL selector);

@interface ZDMBroadcastProxy (Container)

/// 代理弱引用所属容器，协议签名单独保存以支持失效后的安全空调用。
- (instancetype)initWithContainer:(ZDMContainer *)container protocol:(Protocol * _Nullable)protocol;

@end

NS_ASSUME_NONNULL_END
