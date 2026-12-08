"""Generate an offline day/night inspection board from the checked production manifest."""
from pathlib import Path
from PIL import Image

ASSET_URL = "../../apps/tianlai/assets/visuals/"


def source(item):
    return ASSET_URL+Path(item["path"]).name


def pair(item, hero=False):
    src=ASSET_URL+item["reduceMotionFallback"] if hero else source(item)
    def half(theme,label):
        return (f'<div class="swatch {theme}"><span>{label}</span>'
                f'<img src="{src}" alt="{item["title"]} · {label}" width="{item["width"]}" height="{item["height"]}"></div>')
    return '<div class="pair">'+half("day","清透日常")+half("sea","深海沉浸")+"</div>"


def still(item):
    return (f'<article>{pair(item)}<h3><a href="{source(item)}">{item["title"]}</a></h3>'
            f'<code>{Path(item["path"]).name}</code>'
            f'<small>{item["width"]} × {item["height"]}　·　{item["bytes"]:,} B</small></article>')


def write_review(studio,assets):
    by_id={asset["id"]:asset for asset in assets}
    loop=by_id["orb-idle-loop"]
    sections=[("states","光球状态",[a for a in assets if a["id"].startswith("orb-") and a!=loop]),
              ("objects","日常物件",[a for a in assets if a["id"].startswith("object-")]),
              ("music","黑胶播放器",[a for a in assets if a["id"].startswith("music-")])]
    nav="".join(f'<a href="#{key}">{title}</a>' for key,title,_ in sections)
    assembly = (f'<figure class="assembly"><div class="platter">'
                f'<span class="label"><img src="{source(by_id["music-cover-neutral"])}" alt=""></span>'
                f'<img class="disc" src="{source(by_id["music-vinyl-disc"])}" alt="">'
                f'<img class="arm" src="{source(by_id["music-tonearm"])}" alt=""></div>'
                '<figcaption>240 dp 唱片合成</figcaption></figure>')
    thumbnails = '<figure class="thumbnails">'+"".join(
        f'<img width="48" height="48" src="{source(a)}" alt="{a["title"]}">'
        for a in sections[1][2])+'<figcaption>48 dp 入口尺寸</figcaption></figure>'
    body="".join(f'<section id="{key}"><h2>{title}</h2>'
                 +({"music":assembly,"objects":thumbnails}.get(key,""))+'<div class="grid">'
                 +"".join(still(a) for a in items)+'</div></section>' for key,title,items in sections)
    html = """<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light"><title>天籁之声 · 三维资产评审</title>
<style>
*{box-sizing:border-box}html{background:#f8fbfd;color:#122033}body{margin:0;font:16px/1.65 "Noto Sans SC","Microsoft YaHei",sans-serif}
header,main,footer{max-width:1220px;margin:auto;padding-inline:clamp(18px,5vw,70px)}
header{display:flex;align-items:center;justify-content:space-between;gap:20px;flex-wrap:wrap;padding-block:20px;border-bottom:1px solid #d3dfe7}
header b{letter-spacing:.12em}nav{display:flex;gap:18px;flex-wrap:wrap}
a{color:#155fa8;text-underline-offset:4px}nav a,h3 a{display:inline-flex;align-items:center;min-height:48px;text-decoration:none}
a:hover{text-decoration:underline}a:focus-visible,button:focus-visible{outline:3px solid #1b76d2;outline-offset:3px}
h1{font-size:clamp(2.1rem,6vw,4.6rem);font-weight:600;letter-spacing:-.06em;line-height:1.1;margin:48px 0 10px}
h2{font-size:clamp(1.5rem,3.2vw,2.5rem);letter-spacing:-.04em;line-height:1.3;margin:0 0 20px}p{margin:0 0 24px;color:#4d6075}
section{margin-block:48px 68px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,290px),1fr));gap:28px 18px}
.pair{display:grid;grid-template-columns:1fr 1fr;overflow:hidden;border-radius:14px}.swatch{position:relative;display:grid;place-items:center;min-width:0}
.day{background:linear-gradient(165deg,#d8eefd,#ecf6fe 40%,#f8fbfd);color:#37536a}.sea{background:#07172c;color:#c9e2f5}
.swatch img{width:100%;height:auto;display:block;aspect-ratio:1;object-fit:contain}.swatch span{position:absolute;top:6px;left:9px;font-size:10px;letter-spacing:.08em}
.hero .swatch img{width:min(78%,350px);margin:16px auto}.hero .swatch span{left:16px;top:12px}
.assembly,.thumbnails{display:flex;align-items:center;justify-content:center;gap:12px;flex-wrap:wrap;margin:0 0 20px;padding:14px;border-radius:14px}
.assembly{background:linear-gradient(#0e2847,#07172c 52%,#040c18);color:#c9e2f5}.thumbnails{background:#f4f6f8}.assembly figcaption,.thumbnails figcaption{font-size:13px}
.platter{position:relative;width:min(240px,78%);aspect-ratio:1}.disc,.label,.arm{position:absolute}.disc{inset:0;width:100%}
.arm{width:60%;left:57%;top:-5%}.label{width:32.5%;aspect-ratio:1;left:33.75%;top:33.75%;border-radius:50%;overflow:hidden}
.label img{width:120%;margin:-10%;display:block}
h3{margin:4px 0 0;font-size:1.12rem}h3 a{color:inherit}code,small{display:block;color:#4d6075;font:13px/1.6 Consolas,monospace;overflow-wrap:anywhere}
.actions{display:flex;align-items:center;gap:16px;flex-wrap:wrap;margin-top:14px}button{min-height:48px;padding:0 18px;border:0;border-radius:24px;color:white;background:#155fa8;font:inherit;cursor:pointer}
button:disabled{background:#4d6075;cursor:default}footer{padding-block:20px 48px;border-top:1px solid #d3dfe7}
@media(max-width:550px){header{gap:0;padding-block:8px}nav{gap:12px}.hero .swatch img{width:100%;margin:12px auto 0}.hero .swatch span{font-size:10px;left:9px;top:7px}}
</style><header><b>天籁之声</b><nav aria-label="资产分类">""" + nav + """</nav></header><main>
<h1>三维资产评审</h1><p>2026.12.08　／　清透日常与深海沉浸</p>
<section class="hero" aria-labelledby="hero-title"><h2 id="hero-title">待机微浮</h2>""" + pair(loop,True) + f"""
<div class="actions"><button type="button" id="toggle">播放循环</button>
<small>3.8 s　／　15 fps　／　{loop['bytes']:,} B　·　<a href="{source(loop)}">WebP 原片</a></small></div>
</section>""" + body + f"""</main><footer><a href="{ASSET_URL}manifest.json">查看生产清单与逐帧校验</a></footer>
<script>
const staticImage="{ASSET_URL}orb-idle.png", loopImage="{source(loop)}";
const media=matchMedia("(prefers-reduced-motion: reduce)");
const toggle=document.getElementById("toggle");
let playing=false;
function preview(requested){{
  playing=requested && !media.matches;
  document.querySelectorAll(".hero img").forEach(img=>img.src=playing?loopImage:staticImage);
  toggle.disabled=media.matches;
  toggle.textContent=media.matches?"已启用减少动态效果":playing?"停止循环":"播放循环";
}}
toggle.addEventListener("click",()=>preview(!playing));
media.addEventListener("change",()=>preview(false));
preview(false);
</script></html>"""
    (studio/"review-board.html").write_text(html, encoding="utf-8")

    # Side-by-side, true-alpha composites, including the decoded WebP poster.
    scale=160
    root=studio.parents[1]/"apps/tianlai"
    sheet=Image.new("RGB",(scale*4,scale*((len(assets)+1)//2)),"#F4F6F8")
    for i,item in enumerate(assets):
        with Image.open(root/item["path"]) as src:
            img=src.convert("RGBA").resize((scale,scale),Image.Resampling.LANCZOS)
        for j,bg in enumerate(["#D8EEFD","#07172C"]):
            tile=Image.new("RGBA",img.size,bg)
            tile.alpha_composite(img)
            sheet.paste(tile.convert("RGB"),((i%2*2+j)*scale,i//2*scale))
    sheet.save(studio/"dual-background-proof.png",optimize=True)
