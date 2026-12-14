"""Build Play Store screenshots (1080x1920) and feature graphic (1024x500)."""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageFilter

shots = Path(sys.argv[1])
out = Path(sys.argv[2])
icon_path = Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)

BOLD = "C:/Windows/Fonts/segoeuib.ttf"
REG = "C:/Windows/Fonts/segoeui.ttf"
SKY, BLUE, DEEP = (0x1A, 0xA6, 0xFF), (0x00, 0x66, 0xFA), (0x00, 0x44, 0xF2)


def gradient(w, h):
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            t = (x / w * 0.6 + y / h * 0.4)
            if t < 0.5:
                a, b, k = SKY, BLUE, t / 0.5
            else:
                a, b, k = BLUE, DEEP, (t - 0.5) / 0.5
            px[x, y] = tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3))
    return img


def rounded(im, r):
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *im.size), r, fill=255)
    im = im.convert("RGBA")
    im.putalpha(mask)
    return im


def centered(draw, text, font, y, width, fill):
    w = draw.textlength(text, font=font)
    draw.text(((width - w) / 2, y), text, font=font, fill=fill)


CAPTIONS = [
    ("1_trips.png", "Lên kế hoạch du lịch", "cùng nhóm bạn"),
    ("2_itinerary.png", "Lịch trình theo giờ", "kèm thời gian di chuyển"),
    ("3_map.png", "Xem cả chuyến đi", "trên bản đồ"),
    ("4_invite.png", "Mời bạn bè", "bằng link hoặc mã phòng"),
    ("5_visited.png", "Đánh dấu tỉnh thành", "bạn đã đặt chân"),
]

W, H = 1080, 1920
title_font = ImageFont.truetype(BOLD, 78)
sub_font = ImageFont.truetype(REG, 52)
bg = gradient(W, H)
for i, (name, t1, t2) in enumerate(CAPTIONS, 1):
    canvas = bg.copy()
    d = ImageDraw.Draw(canvas)
    centered(d, t1, title_font, 110, W, "white")
    centered(d, t2, sub_font, 210, W, (230, 240, 255))
    phone = Image.open(shots / name).convert("RGB")
    phone = phone.crop((0, 70, phone.width, phone.height - 40))  # drop status/nav bars
    target_h = H - 340 - 70
    scale = target_h / phone.height
    phone = phone.resize((int(phone.width * scale), target_h), Image.LANCZOS)
    phone = rounded(phone, 44)
    x = (W - phone.width) // 2
    shadow = Image.new("RGBA", (phone.width + 60, phone.height + 60), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((30, 30, phone.width + 30, phone.height + 30), 44, fill=(0, 20, 80, 110))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    canvas.paste(shadow, (x - 30, 340 - 18), shadow)
    canvas.paste(phone, (x, 340), phone)
    canvas.save(out / f"screenshot_{i}.png")

# Feature graphic 1024x500
fg = gradient(1024, 500)
d = ImageDraw.Draw(fg)
icon = Image.open(icon_path).convert("RGB").resize((220, 220), Image.LANCZOS)
fg.paste(rounded(icon, 48), (80, 140), rounded(icon, 48))
d.text((340, 150), "PlanteraGo", font=ImageFont.truetype(BOLD, 92), fill="white")
d.text((344, 275), "Lên lịch trình du lịch cùng nhóm", font=ImageFont.truetype(REG, 44), fill=(230, 240, 255))
fg.save(out / "feature_graphic_1024x500.png")
print("ok", sorted(p.name for p in out.iterdir()))
