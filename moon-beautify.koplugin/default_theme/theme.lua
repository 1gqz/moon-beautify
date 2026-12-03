-- 月读初始配置：应用它等于把壁纸、锁屏、界面字体和全部美化配置回到月读默认。
-- 壁纸 / 锁屏 / 字体部件的空配置会让每个键回到月读的 defaults；没有美化键，整包应用时美化配置被清空。
return {
  kind = "moonbeautify-theme",
  version = 2,
  name = "月读默认",
  author = "Ankio",
  parts = {
    { slot = "wallpaper", type = "wallpaper", label = "界面壁纸", conf = {} },
    { slot = "lockscreen", type = "lockscreen", label = "锁屏壁纸", conf = {} },
    { slot = "font", type = "font", label = "界面字体", conf = {} },
  },
}
