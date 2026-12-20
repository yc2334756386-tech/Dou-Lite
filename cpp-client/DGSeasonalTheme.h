#pragma once
#import <UIKit/UIKit.h>
#include "SeasonalTheme.hpp"

extern NSNotificationName const DGSeasonalThemeChanged;
void DGRefreshSeasonalTheme(void);
void DGApplySeasonalThemeConfiguration(NSDictionary *configuration);
douglass::SeasonalTheme DGCurrentSeasonalTheme(void);
UIImage *DGChristmasHatImage(void);

@interface DGSeasonalSnowView : UIView
- (void)setSnowIntensity:(NSInteger)intensity;
@end
