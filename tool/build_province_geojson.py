"""Build assets/geo/vn_provinces_34.json: the 34 provinces (from 1 July 2025) as simplified GeoJSON.

Source: geoBoundaries gbOpen VNM ADM1 (63 former provinces, public domain). The 2025 merger
(Nghị quyết 202/2025/QH15) joined whole former provinces, so each new province is the union of
the former ones listed in MERGES. Run:

    uv run --with shapely python tool/build_province_geojson.py <geoBoundaries-VNM-ADM1.geojson>
"""

import json
import sys
import unicodedata
from pathlib import Path

from shapely.geometry import MultiPolygon, Polygon, mapping, shape
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parents[1]
PROVINCES = ROOT / "backend" / "app" / "data" / "provinces.json"
OUT = ROOT / "assets" / "geo" / "vn_provinces_34.json"

# New province code -> former provinces (geoBoundaries shapeName) merged into it.
MERGES: dict[str, list[str]] = {
    "01": ["Hà Nội"],
    "04": ["Cao Bằng"],
    "08": ["Tuyên Quang", "Hà Giang"],
    "11": ["Điện Biên"],
    "12": ["Lai Châu"],
    "14": ["Sơn La"],
    "15": ["Lào Cai", "Yên Bái"],
    "19": ["Thái Nguyên", "Bắc Kạn"],
    "20": ["Lạng Sơn"],
    "22": ["Quảng Ninh"],
    "24": ["Bắc Ninh", "Bắc Giang"],
    "25": ["Phú Thọ", "Vĩnh Phúc", "Hòa Bình"],
    "31": ["Hải Phòng", "Hải Dương"],
    "33": ["Hưng Yên", "Thái Bình"],
    "37": ["Ninh Bình", "Hà Nam", "Nam Định"],
    "38": ["Thanh Hóa"],
    "40": ["Nghệ An"],
    "42": ["Hà Tĩnh"],
    "44": ["Quảng Trị", "Quảng Bình"],
    "46": ["Thừa Thiên Huế"],
    "48": ["Đà Nẵng", "Quảng Nam"],
    "51": ["Quảng Ngãi", "Kon Tum"],
    "52": ["Gia Lai", "Bình Định"],
    "56": ["Khánh Hòa", "Ninh Thuận"],
    "66": ["Đắk Lắk", "Phú Yên"],
    "68": ["Lâm Đồng", "Đắk Nông", "Bình Thuận"],
    "75": ["Đồng Nai", "Bình Phước"],
    "79": ["Ho Chi Minh", "Bình Dương", "Bà Rịa–Vũng Tàu", "Côn Đảo"],
    "80": ["Tây Ninh", "Long An"],
    "82": ["Đồng Tháp", "Tiền Giang"],
    "86": ["Vĩnh Long", "Bến Tre", "Trà Vinh"],
    "91": ["An Giang", "Kiên Giang"],
    "92": ["Cần Thơ", "Sóc Trăng", "Hậu Giang"],
    "96": ["Cà Mau", "Bạc Liêu"],
}

TOLERANCE = 0.006  # degrees (~650 m): invisible at phone-screen scale
MIN_AREA = 0.0004  # drop specks of coast smaller than this (deg²) ...
OFFSHORE_LNG = 110.0  # ... but keep every island of Hoàng Sa and Trường Sa


def _key(name: str) -> str:
    return unicodedata.normalize("NFC", name).strip()


def _rounded(geom: dict) -> dict:
    def ring(coords: list) -> list:
        return [[round(x, 4), round(y, 4)] for x, y in coords]

    if geom["type"] == "Polygon":
        return {"type": "Polygon", "coordinates": [ring(r) for r in geom["coordinates"]]}
    return {
        "type": "MultiPolygon",
        "coordinates": [[ring(r) for r in poly] for poly in geom["coordinates"]],
    }


def main(source: Path) -> None:
    data = json.loads(source.read_text(encoding="utf-8"))
    former = {_key(f["properties"]["shapeName"]): shape(f["geometry"]) for f in data["features"]}
    provinces = {p["code"]: p for p in json.loads(PROVINCES.read_text(encoding="utf-8"))}
    assert set(MERGES) == set(provinces), "MERGES must list exactly the 34 codes"
    used = [name for names in MERGES.values() for name in names]
    assert sorted(used) == sorted(former), (set(former) - set(used), set(used) - set(former))

    features = []
    for code, names in MERGES.items():
        merged = unary_union([former[n].buffer(0) for n in names])
        parts = list(merged.geoms) if isinstance(merged, MultiPolygon) else [merged]
        kept = [
            p.simplify(TOLERANCE, preserve_topology=True) if p.bounds[0] < OFFSHORE_LNG else p
            for p in parts
            if p.area >= MIN_AREA or p.bounds[0] >= OFFSHORE_LNG
        ]
        kept = [Polygon(p.exterior) for p in kept if not p.is_empty]  # no inner holes
        geom = kept[0] if len(kept) == 1 else MultiPolygon(kept)
        province = provinces[code]
        features.append(
            {
                "type": "Feature",
                "properties": {"code": code, "name": province["name"], "slug": province["slug"]},
                "geometry": _rounded(mapping(geom)),
            }
        )

    OUT.write_text(
        json.dumps({"type": "FeatureCollection", "features": features}, ensure_ascii=False,
                   separators=(",", ":")),
        encoding="utf-8",
    )
    points = sum(
        len(r)
        for f in features
        for poly in (
            [f["geometry"]["coordinates"]]
            if f["geometry"]["type"] == "Polygon"
            else f["geometry"]["coordinates"]
        )
        for r in poly
    )
    print(f"wrote {OUT} ({OUT.stat().st_size // 1024} KB, {len(features)} provinces, {points} points)")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
