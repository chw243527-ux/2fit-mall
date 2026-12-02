class KakaoWebLoginResult {
  final String accessToken;
  final String kakaoId;
  final String email;
  final String name;
  final String photoUrl;

  const KakaoWebLoginResult({
    required this.accessToken,
    required this.kakaoId,
    required this.email,
    required this.name,
    required this.photoUrl,
  });
}

Future<KakaoWebLoginResult?> loginWithKakaoWeb() async => null;

Future<void> logoutKakaoWeb() async {}

bool hasPendingKakaoRedirect() => false;
