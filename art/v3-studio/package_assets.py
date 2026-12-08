"""Package transparent Blender renders, encode the loop, and inspect every delivery frame."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image, ImageFilter, ImageSequence

from review import write_review

STUDIO = Path(__file__).resolve().parent
ROOT = STUDIO.parents[1]
OUT = ROOT / "apps/tianlai/assets/visuals"
BUILD = STUDIO / "build"
DAY = "#D8EEFD"
SEA = "#07172C"
NAMES = {
    "orb-idle": "待机", "orb-listening": "聆听", "orb-thinking": "思考",
    "orb-speaking": "说话", "orb-waiting": "等待", "orb-executing": "执行中",
    "orb-idle-loop": "待机微浮", "object-voice-journal": "声音手札",
    "object-health-diet": "健康饮食", "object-growth-album": "成长相册",
    "music-vinyl-disc": "黑胶唱片", "music-tonearm": "哑光唱针",
    "music-cover-neutral": "深海月汐", "object-memory-envelope": "记忆信封",
}
FRAMES = 57
FPS = 15
LOOP_SIZE = 288
LOOP = "orb-idle-loop"


def prepare_image(name):
    with Image.open(BUILD / (name + ".png")) as src:
        img = src.convert("RGBA")
    if name == "music-vinyl-disc":
        # Restore the subpixel groove modulation lost to the Cycles denoiser.
        # Evaluate at pixel centres; the geometry pass owns the bevel and cutout.
        data = np.array(img)
        yy, xx = np.indices(data.shape[:2], dtype=float) - (img.width-1)/2
        radius = np.hypot(xx,yy)
        angle = np.arctan2(yy,xx)
        lobe = np.abs(np.cos(angle+.82+.09*radius/img.width))**10
        groove = np.cos(radius*2*math.pi/2.85)
        mask = np.clip((radius-104)/5,0,1)*np.clip((287-radius)/5,0,1)
        highlight = mask*(lobe*23+groove*(2+4*lobe))
        rgb = data[:,:,:3].astype(float)+highlight[:,:,None]*np.array([.85,.98,1.07])
        data[:,:,:3] = np.clip(3*np.rint(rgb/3),0,255).astype(np.uint8)
        data[data[:,:,3]==0]=0
        img = Image.fromarray(data)
    if name == "music-cover-neutral":
        # The enamel tile is opaque. Extend its solid edge colours into the
        # antialiased perimeter without changing the renderer's alpha coverage.
        data = np.array(img)
        alpha = data[:,:,3]
        core = alpha == 255
        colors = data[:,:,:3]*core[:,:,None]
        weights = np.zeros(core.shape, dtype=float)
        total = np.zeros(colors.shape, dtype=float)
        for dy in range(-2,3):
            for dx in range(-2,3):
                weight = 1/(1+dx*dx+dy*dy)
                total += weight*np.roll(colors,(dy,dx),(0,1))
                weights += weight*np.roll(core,(dy,dx),(0,1))
        edge = (alpha>0)&(alpha<255)&(weights>0)
        data[edge,:3] = np.rint(total[edge]/weights[edge,None]).astype(np.uint8)
        img = Image.fromarray(data)
    if name.startswith("orb-"):
        # Cycles uses stochastic transparent rays on the water skin. Soften the
        # optical coverage in premultiplied space, preserving the opaque relief.
        premul = img.convert("RGBa")
        blurred = Image.merge("RGBa", tuple(c.filter(ImageFilter.GaussianBlur(1.2)) for c in premul.split()))
        alpha = img.getchannel("A")
        weight = alpha.point(lambda a: min(255, (255-a)*3) if a else 0)
        img = Image.composite(blurred, premul, weight).convert("RGBA")
    img.save(OUT / (name + ".png"), optimize=True, compress_level=9)


def encode_loop(ffmpeg):
    folder = BUILD / "idle-frames"
    folder.mkdir(exist_ok=True)
    img = Image.open(OUT / "orb-idle.png").convert("RGBA")
    size = LOOP_SIZE
    for i in range(FRAMES):
        phase = math.tau*i/FRAMES
        # Sample one continuous period, omitting the duplicate endpoint. The
        # first pose is also the Reduce Motion fallback at the same framing.
        scale = 1+.009*(1-math.cos(phase))
        inv = img.width/(size*scale)
        dx = .85*math.sin(phase)
        dy = 1.6*(math.cos(phase)-1)
        affine = (inv,0,img.width/2-inv*(size/2+dx),0,inv,img.height/2-inv*(size/2+dy))
        frame = img.transform((size,size), Image.Transform.AFFINE, affine, Image.Resampling.BICUBIC)
        frame.save(folder / f"{i:03}.png")
    subprocess.run([ffmpeg,"-hide_banner","-loglevel","error","-y","-framerate",str(FPS),
                    "-i",str(folder/"%03d.png"),"-frames:v",str(FRAMES),"-c:v","libwebp_anim",
                    "-quality","72","-compression_level","3","-loop","0",str(OUT/(LOOP+".webp"))],check=True)
    # Set the WebP animation canvas to clear even in decoders which honour
    # ANIM background on disposal. Preserve the encoded image bitstreams.
    path = OUT/(LOOP+".webp")
    data = bytearray(path.read_bytes())
    cursor, frame = 12, 0
    while cursor+8 <= len(data):
        tag = data[cursor:cursor+4]
        length = int.from_bytes(data[cursor+4:cursor+8],"little")
        payload = cursor+8
        if tag == b"ANIM":
            data[payload:payload+4] = bytes(4)
        if tag == b"ANMF":
            duration = round(1000*(frame+1)/FPS)-round(1000*frame/FPS)
            data[payload+12:payload+15] = duration.to_bytes(3,"little")
            frame += 1
        cursor = payload+length+(length%2)
    require(frame == FRAMES and cursor == len(data),"Unexpected WebP chunk structure")
    path.write_bytes(data)


def require(valid, message):
    if not valid:
        raise ValueError(message)


def check_file(name, ffmpeg_version):
    animated = name == LOOP
    filename = name + (".webp" if animated else ".png")
    path = OUT / filename
    size = path.stat().st_size
    require(size <= (600000 if animated else 300000), f"{filename} exceeds budget: {size}")
    with Image.open(path) as image:
        image.verify()
    with Image.open(path) as image:
        width, height = image.size
        expected = LOOP_SIZE if animated else 640 if name == "music-vinyl-disc" else 512
        require(width == height == expected, f"{filename} dimensions")
        require(image.n_frames == (FRAMES if animated else 1), f"{filename} frame count")
        durations, diffs = [], []
        first = last = None
        min_clear = min_partial = width*height
        max_white = 0
        for frame in ImageSequence.Iterator(image):
            require("A" in frame.getbands(), f"{filename} missing alpha channel")
            data = np.asarray(frame.convert("RGBA"))
            a = data[:,:,3]
            clear = int((a==0).sum())
            partial = int(((a>0)&(a<255)).sum())
            require(clear > .035*a.size and a.max()==255 and partial>0, f"{filename} alpha coverage")
            require(not any(side.any() for side in (a[0],a[-1],a[:,0],a[:,-1])), f"{filename} clips the canvas")
            min_clear, min_partial = min(min_clear,clear), min(min_partial,partial)
            rgb = data[:,:,:3]
            edge = (a>=16)&(a<=220)
            white = int((edge&(rgb.min(axis=2)>245)&(np.ptp(rgb,axis=2)<9)).sum())
            max_white = max(max_white,white)
            if name.startswith("music-"):
                require(white==0, f"{filename}: neutral white translucent pixels {white}")
            if name == "music-vinyl-disc":
                yy,xx=np.ogrid[:height,:width]
                require((a[(xx-319.5)**2+(yy-319.5)**2<99**2]==0).all(),"Obstructed centre cutout")
            if animated:
                durations.append(frame.info["duration"])
                composite = Image.new("RGBA",(width,height),SEA)
                composite.alpha_composite(frame.convert("RGBA"))
                pixels = np.asarray(composite.convert("RGB"),dtype=float)
                if last is None:
                    first = pixels
                else:
                    diffs.append(float(np.abs(pixels-last).mean()))
                last = pixels
        geometry = {}
        if name == "music-vinyl-disc":
            geometry = {"centerPx":[320,320],"coverApertureRadiusPx":102,
                        "recommendedCoverDiameterPx":208,"rotationPeriodMs":22000}
        if name == "music-tonearm":
            geometry = {"pivotNormalized":[round(.5+.65/3.55,6),round(.5-.87/3.55,6)],"parkAngleDegrees":-12}
        if name == "music-cover-neutral":
            geometry = {"artworkBoundsPx": list(image.getchannel("A").getbbox())}
        record = {"id":name,"title":NAMES[name],"path":"assets/visuals/"+filename,"width":width,
                  "height":height,"bytes":size,"sha256":hashlib.sha256(path.read_bytes()).hexdigest(),
                  "alpha":{"valid":True,"frameCountChecked":image.n_frames,"fullyTransparentPixelsMin":min_clear,
                           "partiallyTransparentPixelsMin":min_partial,"maxNearWhitePartialPixels":max_white,
                           "canvasPerimeterTransparent":True},"reduceMotionFallback":("orb-idle" if animated else name)+".png",
                  "sourceTools":["Blender 5.2.3 LTS / Cycles","Pillow"]+([ffmpeg_version+" / libwebp_anim"] if animated else [])}
        if geometry:
            record["placement"] = geometry
        if animated:
            seam=float(np.abs(first-last).mean())
            require(image.info["background"][3]==0 and image.info["loop"]==0 and sum(durations)==3800,
                    f"WebP canvas or timing mismatch {durations}")
            require(0 < seam <= 1.35*max(diffs) and min(diffs)>0, f"Loop seam {seam}, range {min(diffs)}..{max(diffs)}")
            record["animation"]={"frames":len(durations),"fps":FPS,"durationMs":sum(durations),
                                 "repeat":"infinite","seamMeanAbsRgbDeltaOnDeepsea":round(seam,4),
                                 "largestAdjacentMeanAbsRgbDeltaOnDeepsea":round(max(diffs),4)}
    return record


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ffmpeg",default="ffmpeg")
    parser.add_argument("--verify-only",action="store_true")
    args=parser.parse_args()
    version=subprocess.check_output([args.ffmpeg,"-version"],text=True,encoding="utf-8").splitlines()[0].split()[2]
    OUT.mkdir(exist_ok=True,parents=True)
    if not args.verify_only:
        for name in NAMES:
            if name != LOOP:
                prepare_image(name)
        encode_loop(args.ffmpeg)
    assets=[check_file(name,"FFmpeg "+version) for name in NAMES]
    for item in assets:
        require((OUT/item["reduceMotionFallback"]).is_file(), item["id"]+" fallback missing")
    manifest={"schemaVersion":1,"pathBase":"apps/tianlai","designRevision":"2026-12-08",
              "reviewBackgrounds":[DAY,SEA,"#F4F6F8"],"legacyReferenceMap":{
              "agent-orb.jpg":"orb-idle.png", **{n+".jpg":n+".png" for n in
              ("object-voice-journal","object-health-diet","object-growth-album")}},
              "assets":assets}
    manifest_path=OUT/"manifest.json"
    if args.verify_only:
        require(json.loads(manifest_path.read_text(encoding="utf-8"))==manifest, "Manifest differs from assets")
    else:
        manifest_path.write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
        write_review(STUDIO,assets)
    for asset in assets:
        print(f"{asset['id']:24s} {asset['width']:3d} px   {asset['bytes']:7d} bytes")


if __name__ == "__main__":
    main()
