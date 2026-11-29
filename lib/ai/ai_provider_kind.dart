/// مزودات التفسير السحابي الاختيارية. لا يتم الاتصال بأي مزود افتراضياً.
enum AiProviderKind { gemini, openRouter }

extension AiProviderKindX on AiProviderKind {
  String get storageKey => switch (this) {
    AiProviderKind.gemini => 'gemini',
    AiProviderKind.openRouter => 'openrouter',
  };

  String get label => switch (this) {
    AiProviderKind.gemini => 'Google Gemini',
    AiProviderKind.openRouter => 'OpenRouter',
  };

  static AiProviderKind parse(String? value) => switch (value) {
    'openrouter' => AiProviderKind.openRouter,
    _ => AiProviderKind.gemini,
  };
}
