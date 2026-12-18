#import "DGPreferences.h"
NSString *const DGCleanShortcutKey=@"douglass.clean.shortcut";
NSString *const DGCommentMaterialKey=@"douglass.comments.material";
NSString *const DGPlaybackControlsGlassKey=@"douglass.playback.controlsGlass";
NSString *const DGCommentRGBKey=@"douglass.comments.rgb";
NSString *const DGDanmakuRGBKey=@"douglass.danmaku.rgb";

UIColor *DGColorFromRGB(NSArray *values) {
 if(values.count!=3)return nil;
 CGFloat channels[3];
 for(NSUInteger index=0;index<3;++index){
  id component=values[index];
  if(![component isKindOfClass:NSNumber.class])return nil;
  const double value=[component doubleValue];
  if(!std::isfinite(value)||value<0||value>255)return nil;
  channels[index]=value/255.;
 }
 return [UIColor colorWithRed:channels[0] green:channels[1] blue:channels[2] alpha:1];
}
NSArray<NSNumber *> *DGCommentRGB(void) {
 NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
 NSArray *saved=[prefs arrayForKey:DGCommentRGBKey];
 if(saved.count==3)return saved;
 NSArray *legacy=[prefs arrayForKey:@"douglass.comments.color"];
 if(legacy.count!=3)return nil;
 NSMutableArray<NSNumber *> *values=[NSMutableArray arrayWithCapacity:3];
 for(id component in legacy){
  if(![component isKindOfClass:NSNumber.class])return nil;
  const double value=[component doubleValue];
  if(!std::isfinite(value)||value<0||value>1)return nil;
  [values addObject:@(std::lround(value*255.))];
 }
 return values;
}
double DGHoldSpeed(void){double speed=[NSUserDefaults.standardUserDefaults doubleForKey:@"douglass.holdMaximum"];return speed>=2&&speed<=4?speed:3;}
void DGRenderDanmaku(UILabel *label,NSString *plain,NSArray *emoticons){
 NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;CGFloat size=[prefs doubleForKey:@"douglass.danmaku.size"];if(size<12||size>28)size=14;
 NSString *fontName=[prefs stringForKey:@"douglass.danmaku.fontName"];UIFont *font=fontName.length?[UIFont fontWithName:fontName size:size]:nil;
 if(!font){NSInteger style=[prefs integerForKey:@"douglass.danmaku.font"];if(style==2)font=[UIFont monospacedSystemFontOfSize:size weight:UIFontWeightSemibold];else{UIFontDescriptor *descriptor=[[UIFont systemFontOfSize:size weight:UIFontWeightSemibold].fontDescriptor fontDescriptorWithDesign:style==1?UIFontDescriptorSystemDesignRounded:style==3?UIFontDescriptorSystemDesignSerif:UIFontDescriptorSystemDesignDefault];font=[UIFont fontWithDescriptor:descriptor size:size];}}
 NSArray *colors=@[UIColor.whiteColor,UIColor.systemYellowColor,UIColor.systemPinkColor,UIColor.systemCyanColor,UIColor.systemGreenColor];
 UIColor *color=DGColorFromRGB([prefs arrayForKey:DGDanmakuRGBKey])?:colors[MIN(4,MAX(0,[prefs integerForKey:@"douglass.danmaku.color"]))];
 label.font=font;label.textColor=color;
 NSMutableAttributedString *text=[DGRichText(plain,emoticons,font,color)mutableCopy];label.attributedText=text;
 id shadow=[prefs objectForKey:@"douglass.danmaku.shadow"];label.layer.shadowColor=UIColor.blackColor.CGColor;label.layer.shadowOpacity=!shadow||[shadow boolValue]?.85:0;label.layer.shadowRadius=2;label.layer.shadowOffset=CGSizeMake(0,1);
}
