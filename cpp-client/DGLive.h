#pragma once
#import "DGCommon.h"

extern NSNotificationName const DGLiveRoomsChanged;
extern NSNotificationName const DGLiveTestRequested;
NSArray<NSDictionary *> *DGCachedLiveRooms(void);
void DGReadLiveRooms(BOOL refresh,DGResult completion);
void DGRememberLiveRoom(NSDictionary *room);
NSDictionary *DGLiveRoomForAuthor(NSString *sec,NSString *uid);
void DGReadLiveRoomForPreview(NSDictionary *room,DGResult completion);
UIViewController *DGMakeLiveRoom(NSDictionary *room,DGBridge *bridge);
UIViewController *DGMakeLiveDirectory(DGBridge *bridge,void (^openRoom)(NSDictionary *,UIView *));
BOOL DGIsLiveRoomPage(UIViewController *page);
void DGApplyWorkZoom(UIViewController *page,UIView *(^source)(UIViewController *));
