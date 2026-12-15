//
//  ZDMediator.h
//  ZDMediator
//
//  Created by Zero.D.Saber on 2023/7/31.
//

#ifndef ZDMediator_h
#define ZDMediator_h

#if __has_include("ZDMOneForAll.h")

#import "ZDMOneForAll.h"
#import "ZDMCommonProtocol.h"
#import "ZDMContext.h"
#import "ZDMServiceResolving.h"
#import "ZDMServiceContainer.h"
#import "ZDMContainer.h" // 导出可独立持有的作用域容器。
#import "ZDMediatorDefine.h"
#import "ZDMBroadcastProxy.h"

#elif __has_include(<ZDMediator/ZDMOneForAll.h>)

#import <ZDMediator/ZDMOneForAll.h>
#import <ZDMediator/ZDMCommonProtocol.h>
#import <ZDMediator/ZDMContext.h>
#import <ZDMediator/ZDMServiceResolving.h>
#import <ZDMediator/ZDMServiceContainer.h>
#import <ZDMediator/ZDMContainer.h> // 保持 framework 导入入口一致。
#import <ZDMediator/ZDMediatorDefine.h>
#import <ZDMediator/ZDMBroadcastProxy.h>

#endif

#endif /* ZDMediator_h */
