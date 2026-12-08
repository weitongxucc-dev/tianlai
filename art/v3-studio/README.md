# 天籁之声 · 三维资产工作室

直接用浏览器打开 [双背景评审板](review-board.html)。点击资产名可查看生产 PNG，点击「播放循环」可在两个背景上同步预览 WebP。系统启用减少动态效果时显示待机静帧。[双底合成图](dual-background-proof.png) 可用于离线对照，顺序与 [生产清单](../../apps/tianlai/assets/visuals/manifest.json) 一致，每件依次为浅底、深底。

## 设计与接入

本批使用 UI/UX 分支 `weitongxucc-dev/ui-ux-lead` 的 2026-12-08 三空间契约和 `designs/prototypes/tianlai-v3-daylight-deepsea/` 参考物件。几何、材质和灯光全部由 Blender 脚本生成。光球的四条弧形树脂带围绕珍珠色内核，外层透明水膜用视角衰减。六种静态姿态分别调整弧带的弯曲、倾角与收拢程度。聆听另有一道水青涟漪。

声音手札的麦克风与装订页、饮食碗、成长相框、记忆信封共用柔光棚与正交轻俯相机。唱片用车削剖面生成沟槽，打包时补采样沟槽反射。默认封面是月下水面的陶瓷浮雕。首批采用原创程序化建模，无外部纹理或图像模型输入。

- 清单的 `path` 相对于 `apps/tianlai/`，`reduceMotionFallback` 和四组 JPG 对照相对于 `assets/visuals/`。WebP 加载失败也可显示 `orb-idle.png`。
- 待机 WebP 使用 288 × 288、15 fps、3.8 秒周期。以第零帧为静态姿态，连续采样微浮变换，末尾直接进入下一周期。减少动态效果时使用同构图的 512 × 512 待机 PNG。
- `waiting` 对应等待用户，`executing` 对应契约中的执行中。业务层可分别映射。
- 唱片按 640 × 640 原画布居中旋转。封面圆片用 208 px 直径垫在透明中心孔下，随唱片等比例缩放。唱针轴点在清单的 `pivotNormalized` 中，从原图左上角计量。PNG 的透明留白属于定位坐标的一部分。
- 单独使用默认封面时，可按 `artworkBoundsPx` 裁出满幅画面。全画布透明边缘便于作为独立物件使用。

## 首批交付记录

以下为生产文件实测大小，14 件共 2,528,287 字节。

| 资产 | 像素 | 字节 |
| --- | ---: | ---: |
| orb-idle.png | 512 × 512 | 146,534 |
| orb-listening.png | 512 × 512 | 179,333 |
| orb-thinking.png | 512 × 512 | 151,219 |
| orb-speaking.png | 512 × 512 | 145,921 |
| orb-waiting.png | 512 × 512 | 167,786 |
| orb-executing.png | 512 × 512 | 144,053 |
| orb-idle-loop.webp | 288 × 288 | 530,404 |
| object-voice-journal.png | 512 × 512 | 134,785 |
| object-health-diet.png | 512 × 512 | 142,304 |
| object-growth-album.png | 512 × 512 | 145,648 |
| object-memory-envelope.png | 512 × 512 | 125,937 |
| music-vinyl-disc.png | 640 × 640 | 252,404 |
| music-tonearm.png | 512 × 512 | 82,134 |
| music-cover-neutral.png | 512 × 512 | 179,825 |

57 帧解码总时长为 3,800 ms。在深海底上，末帧至首帧的平均 RGB 绝对差为 0.833（满幅 255），其余相邻帧最大为 1.209。三件音乐资产的半透明区域均检测到 0 个近白像素。

Ego Browser 在 390 × 844 CSS 像素下打开本地页面，35 个预览图实例全部解码，页面横向滚动宽度为 390 px。点击播放后加载 WebP，切换系统减少动态效果后回到静帧并禁用播放。[390 px 评审板截图](review-mobile.png)

## 在本机复现

在仓库根目录用 PowerShell 运行。环境为 Blender 5.2.3 LTS（Cycles CPU）、Python 3.12、Pillow 13.0.0、NumPy 2.5.5 与 FFmpeg 9.0.2（含 libwebp_anim）。

```powershell
& 'D:/blender.exe' --background --factory-startup --python-exit-code 1 --python 'art/v3-studio/render.py'
& 'C:/Users/T14/AppData/Local/Programs/Python/Python312/python.exe' 'art/v3-studio/package_assets.py' --ffmpeg 'E:/yaohe-dev/tools/ffmpeg/bin/ffmpeg.exe'
& 'C:/Users/T14/AppData/Local/Programs/Python/Python312/python.exe' 'art/v3-studio/package_assets.py' --ffmpeg 'E:/yaohe-dev/tools/ffmpeg/bin/ffmpeg.exe' --verify-only
```

Blender 命令末尾可加 `-- object-health-diet music-tonearm` 仅重绘指定源图。未压缩序列的中间帧位于 `build/idle-frames/`，源渲染位于 `build/`。

验证脚本重新解码每一帧，检查完整性、尺寸、十进制字节上限、Alpha 覆盖、四周留白、回退文件和哈希。它还检查唱片中心透明区、音乐三件在半透明区域的近白色像素、动效循环次数、总时长以及跨周期帧差。双底图和评审板供人工确认材质与边缘。交付验证范围为资产文件和浏览器预览，Android 上的帧耗时与 Flutter 页面接入由集成方验收。
