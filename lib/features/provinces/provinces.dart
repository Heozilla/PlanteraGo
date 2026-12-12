/// The 34 provinces and cities from 1 July 2025 (Quyết định 19/2025/QĐ-TTg).
/// Same codes as the backend (`backend/app/data/provinces.json`) and the map asset.
library;

class Province {
  const Province(this.code, this.name, this.shortName);

  /// Two-digit code from the official list.
  final String code;

  /// Full name, e.g. "Thành phố Hà Nội".
  final String name;

  /// Without "Tỉnh" / "Thành phố", e.g. "Hà Nội".
  final String shortName;
}

const kProvinces = <Province>[
  Province('01', 'Thành phố Hà Nội', 'Hà Nội'),
  Province('04', 'Tỉnh Cao Bằng', 'Cao Bằng'),
  Province('08', 'Tỉnh Tuyên Quang', 'Tuyên Quang'),
  Province('11', 'Tỉnh Điện Biên', 'Điện Biên'),
  Province('12', 'Tỉnh Lai Châu', 'Lai Châu'),
  Province('14', 'Tỉnh Sơn La', 'Sơn La'),
  Province('15', 'Tỉnh Lào Cai', 'Lào Cai'),
  Province('19', 'Tỉnh Thái Nguyên', 'Thái Nguyên'),
  Province('20', 'Tỉnh Lạng Sơn', 'Lạng Sơn'),
  Province('22', 'Tỉnh Quảng Ninh', 'Quảng Ninh'),
  Province('24', 'Tỉnh Bắc Ninh', 'Bắc Ninh'),
  Province('25', 'Tỉnh Phú Thọ', 'Phú Thọ'),
  Province('31', 'Thành phố Hải Phòng', 'Hải Phòng'),
  Province('33', 'Tỉnh Hưng Yên', 'Hưng Yên'),
  Province('37', 'Tỉnh Ninh Bình', 'Ninh Bình'),
  Province('38', 'Tỉnh Thanh Hóa', 'Thanh Hóa'),
  Province('40', 'Tỉnh Nghệ An', 'Nghệ An'),
  Province('42', 'Tỉnh Hà Tĩnh', 'Hà Tĩnh'),
  Province('44', 'Tỉnh Quảng Trị', 'Quảng Trị'),
  Province('46', 'Thành phố Huế', 'Huế'),
  Province('48', 'Thành phố Đà Nẵng', 'Đà Nẵng'),
  Province('51', 'Tỉnh Quảng Ngãi', 'Quảng Ngãi'),
  Province('52', 'Tỉnh Gia Lai', 'Gia Lai'),
  Province('56', 'Tỉnh Khánh Hòa', 'Khánh Hòa'),
  Province('66', 'Tỉnh Đắk Lắk', 'Đắk Lắk'),
  Province('68', 'Tỉnh Lâm Đồng', 'Lâm Đồng'),
  Province('75', 'Tỉnh Đồng Nai', 'Đồng Nai'),
  Province('79', 'Thành phố Hồ Chí Minh', 'Hồ Chí Minh'),
  Province('80', 'Tỉnh Tây Ninh', 'Tây Ninh'),
  Province('82', 'Tỉnh Đồng Tháp', 'Đồng Tháp'),
  Province('86', 'Tỉnh Vĩnh Long', 'Vĩnh Long'),
  Province('91', 'Tỉnh An Giang', 'An Giang'),
  Province('92', 'Thành phố Cần Thơ', 'Cần Thơ'),
  Province('96', 'Tỉnh Cà Mau', 'Cà Mau'),
];

final kProvinceByCode = {for (final p in kProvinces) p.code: p};
