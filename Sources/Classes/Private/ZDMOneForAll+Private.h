//
//  ZDMOneForAll+Private.h
//  ZDMediator
//
//  Created by Zero_D_Saber on 2025/7/29.
//

#import "ZDMOneForAll.h"
#import "ZDMDefaultContainer.h"

// 兼容外观只拥有一个默认容器，不再持有另一套注册表。
@interface ZDMOneForAll ()

@property (nonatomic, strong) ZDMDefaultContainer *defaultContainer;

@end
