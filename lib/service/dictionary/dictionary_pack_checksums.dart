// Sizes and SHA-256 values from the dictionary-packs-v1 manifest.
part of 'dictionary_catalog.dart';

const _packChecksums = <String, ({int bytes, String sha256})>{
  'en-en': (
    bytes: 7300085,
    sha256: '254da86d9b8bf71a18d7a1831ba585f67ced265fb8e888f3635e9bf9315a7273',
  ),
  'en-zh': (
    bytes: 2231295,
    sha256: 'e0fa42ed07921e3d8b7d6fb73f6772a213bdca12efecb5457bedadea21e2d877',
  ),
  'ja-zh': (
    bytes: 3364153,
    sha256: 'ca307d3339b8202ada6969b0cb9fbea0d4e01b1c39540794ae4f82a4c5b5cb66',
  ),
  'ja-ja': (
    bytes: 5703934,
    sha256: 'a585d194ae16bb4b222819bcd72b72a9bd37353bcacd0eb871604f2fd78923e5',
  ),
  'zh-zh': (
    bytes: 20571591,
    sha256: '658d398328233df9dd31c83d5a73c133849bd9160c8ff4ae64105c4202d1048e',
  ),
};
