var __imp = new JavaImporter();
__imp.importPackage(Packages.cn.hutool.crypto.digest, Packages.cn.hutool.core.util, Packages.cn.hutool.core.codec);
var __sig = '';
with (__imp) {
  var params = [__params, __extra].join('&').split('&').sort().join('&').replace(new RegExp('^&+'), '');
  var md5 = function (s) { return DigestUtil.md5Hex(s); };
  var rStr = function (s) { return StrUtil.reverse(s); };
  var Hex = function (n) { return n.toString(16).padStart(2, '0'); };
  var rHex = function (n) { return parseInt(rStr(Hex(n)), 16); };
  var rBin = function (n) { return parseInt(rStr(n.toString(2).padStart(8, '0')), 2); };
  var hex = md5(params) + '00000000' + md5(__ck);
  var len = 0x14;
  var key = [0xDF, 0x77, 0xB9, 0x40, 0xB9, 0x9B, 0x84, 0x83, 0xD1, 0xB9, 0xCB, 0xD1, 0xF7, 0xC2, 0xB9, 0x85, 0xC3, 0xD0, 0xFB, 0xC3];
  var pl = [];
  for (var i = 0; i < 9; i += 4) {
    var t = hex.substring(8 * i, 8 * (i + 1));
    for (var q = 0; q < 4; q++) pl.push(parseInt(t.substring(q * 2, (q + 1) * 2), 16));
  }
  pl.push(0x0, 0x6, 0xB, 0x1C);
  var T = Math.floor(Date.now() / 1000);
  pl.push((T >> 24) & 0xFF, (T >> 16) & 0xFF, (T >> 8) & 0xFF, T & 0xFF);
  var eor = pl.map(function (v, idx) { return v ^ key[idx % len]; });
  for (var i2 = 0; i2 < len; i2++) {
    var A = rHex(eor[i2]);
    var B = eor[(i2 + 1) % len];
    var C = rBin(A ^ B);
    eor[i2] = ((C ^ 0xFFFFFFFF) ^ len) & 0xFF;
  }
  var out = '';
  for (var p = 0; p < eor.length; p++) out += Hex(eor[p]);
  __sig = '0404b0d30000' + out;
}
__sig;
