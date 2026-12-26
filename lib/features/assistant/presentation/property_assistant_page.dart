import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_router.dart';
import '../../../core/errors/exceptions.dart';
import '../../home/data/models/ai_search_response_model.dart';
import '../../home/home_dependencies.dart';

class PropertyAssistantPage extends StatefulWidget {
  const PropertyAssistantPage({super.key});

  @override
  State<PropertyAssistantPage> createState() => _PropertyAssistantPageState();
}

class _PropertyAssistantPageState extends State<PropertyAssistantPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  final _messages = <_Message>[];
  Completer<void>? _request;
  String? _lastQuery;
  String? _failedQuery;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void dispose() {
    _request?.complete();
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  bool _replyInArabic(String text) {
    final arabic = RegExp(r'[\u0621-\u063A\u0641-\u064A\u066E-\u06D3]')
        .allMatches(text)
        .length;
    final english = RegExp(r'[a-zA-Z]').allMatches(text).length;
    if (arabic == 0 && english == 0) return _ar;
    return arabic >= english;
  }

  String? _helpAnswer(String text, bool inArabic) {
    final question = text.toLowerCase();
    if (RegExp(r'^(hi|hello|hey|مرحبا|مرحباً|أهلا|أهلاً|السلام عليكم)[.!؟! ]*$')
        .hasMatch(question)) {
      return inArabic
          ? 'أهلًا! احكيلي بأي منطقة بتدور، شراء أو إيجار، وقديش ميزانيتك.'
          : 'Hi! Tell me where you are looking, whether you want to buy or rent, and your budget.';
    }
    if (RegExp(
      r'forgot password|reset password|نسيت كلمة المرور|استعادة كلمة المرور',
    ).hasMatch(question)) {
      return inArabic
          ? 'من شاشة تسجيل الدخول، اضغط «نسيت كلمة المرور» واتبع خطوات التحقق وإعادة التعيين.'
          : 'On the sign-in screen, choose Forgot password and follow the verification and reset steps.';
    }
    if (RegExp(r'how (do|can|to).* (add|list|post)|كيف.*(أضيف|اضيف|أنشر|انشر)')
        .hasMatch(question)) {
      return inArabic
          ? 'افتح «عقاراتي»، واضغط «إضافة عقار». عبّي البيانات وأرفق الصور والموقع، وبعدين أرسل العقار للمراجعة.'
          : 'Open My Properties and select Add Property. Fill in the details, add the photos and location, and submit it for review.';
    }
    if (RegExp(
      r'how.*(favorite|favourite|save a property)|كيف.*(أحفظ|احفظ|المفضلة)',
    ).hasMatch(question)) {
      return inArabic
          ? 'اضغط القلب على العقار. بتقدر تلاقيه بعدها في «المفضلة».'
          : 'Tap the heart on a property to find it later in Favorites.';
    }
    return null;
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _request != null) return;
    _input.clear();
    final help = _helpAnswer(text, _replyInArabic(text));
    setState(() {
      _failedQuery = null;
      _messages.add(_Message(text, user: true));
      if (help != null) _messages.add(_Message(help));
    });
    _scrollToLatest();
    if (help == null) await _search(text);
  }

  Future<void> _search(String query) async {
    if (_request != null) return;
    final inArabic = _replyInArabic(query);
    final request = Completer<void>();
    setState(() {
      _request = request;
      _failedQuery = null;
    });
    _scrollToLatest();

    _Message reply;
    try {
      final result = await HomeDependencies.aiContextualSearch(
        query,
        abortTrigger: request.future,
        language: inArabic ? 'ar' : 'en',
      );
      if (!mounted || _request != request) return;
      _lastQuery = query;
      final properties = result.properties
          .where((entry) => entry.property.id > 0)
          .take(5)
          .toList(growable: false);
      final clarification = result.understood.clarificationMessage;
      if (clarification != null) {
        reply = _Message(
          _replyInArabic(clarification) == inArabic
              ? clarification
              : (inArabic
                    ? 'ممكن توضح نوع العقار والمنطقة والميزانية اللي بدك إياها؟'
                    : 'Could you clarify the property type, area, and budget?'),
        );
      } else if (properties.isEmpty) {
        reply = _Message(
          inArabic
              ? 'ما لقيت عقارات لهالطلب. جرّب تحدد المنطقة والميزانية، أو وسّع نطاق البحث.'
              : 'I found no listings for this request. Try specifying an area and budget, or broadening the search.',
        );
      } else {
        reply = _Message(
          inArabic
              ? 'هاي أول ${properties.length} نتائج حسب طلبك. افتح أي عقار للتفاصيل، أو عدّل طلبك.'
              : 'Here are the first ${properties.length} results for your request. Open a listing for details, or refine your request.',
          properties: properties,
          inArabic: inArabic,
        );
      }
    } catch (error) {
      if (!mounted || _request != request) return;
      _failedQuery = query;
      reply = _Message(
        error is NetworkException
            ? (inArabic ? 'ما في اتصال بالإنترنت.' : 'You are offline.')
            : error is ApiException && _replyInArabic(error.message) == inArabic
            ? error.message
            : (inArabic
                  ? 'تعذّر البحث الآن. جرّب مرة ثانية.'
                  : 'Search is unavailable. Please try again.'),
      );
    }
    if (!mounted || _request != request) return;
    request.complete();
    setState(() {
      _request = null;
      _messages.add(reply);
    });
    _scrollToLatest();
  }

  void _editRequest(String text) {
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = _request != null;
    final options = _ar
        ? ['شقة للإيجار في دبي', 'كيف أضيف عقار؟', 'كيف أحفظ عقار؟']
        : [
            'Apartment for rent in Dubai',
            'How do I add a property?',
            'How do I save a property?',
          ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_ar ? 'المساعد العقاري' : 'Property assistant'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  _bubble(
                    _Message(
                      _ar
                          ? 'احكيلي شو العقار اللي بتدور عليه، أو اسألني عن استخدام VibeLocate.'
                          : 'Describe the property you want, or ask how to use VibeLocate.',
                    ),
                  ),
                  if (_messages.isEmpty)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final option in options)
                          ActionChip(
                            label: Text(option),
                            onPressed: () {
                              _editRequest(option);
                              _send();
                            },
                          ),
                      ],
                    ),
                  for (final message in _messages) ...[
                    _bubble(message),
                    for (final result in message.properties)
                      _listing(result, inArabic: message.inArabic ?? _ar),
                  ],
                  if (waiting)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: LinearProgressIndicator(),
                    ),
                  if (_failedQuery case final query?)
                    TextButton(
                      onPressed: () => _search(query),
                      child: Text(_ar ? 'إعادة المحاولة' : 'Retry'),
                    ),
                  if (!waiting && _lastQuery != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () => _editRequest(_lastQuery!),
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(_ar ? 'عدّل طلب البحث' : 'Refine search'),
                      ),
                    ),
                ],
              ),
            ),
            Material(
              color: theme.colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        maxLength: 500,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: _ar ? 'اكتب رسالتك' : 'Write a message',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: _ar ? 'إرسال' : 'Send',
                      onPressed: waiting ? null : _send,
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(_Message message) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: message.user
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: message.user
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: SelectableText(
          message.text,
          textDirection: _replyInArabic(message.text)
              ? TextDirection.rtl
              : TextDirection.ltr,
          style: TextStyle(
            color: message.user ? colors.onPrimaryContainer : colors.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _listing(AiSearchPropertyModel result, {required bool inArabic}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final property = result.property;
    final title =
        ((inArabic ? property.titleAr : property.titleEn) ?? property.title)
            .trim();
    final amount = property.price;
    final price = amount > 0 && amount.isFinite
        ? '${amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2)} ${property.currency}'
              .trim()
        : null;
    final location = property.location;
    final area =
        [
              inArabic ? location?.neighborhoodAr : location?.neighborhoodEn,
              location?.neighborhoodName,
              location?.addressLine1,
            ]
            .whereType<String>()
            .map((text) => text.trim())
            .firstWhere((text) => text.isNotEmpty, orElse: () => '');
    final imageUrl = property.primaryImage?.imageUrl.trim() ?? '';
    final placeholder = ColoredBox(
      color: colors.primaryContainer,
      child: Center(
        child: Icon(Icons.home_outlined, color: colors.onPrimaryContainer),
      ),
    );

    void openProperty() {
      Navigator.of(context)
          .pushNamed(AppRouter.propertyDetails, arguments: property.id);
    }

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          margin: const EdgeInsets.only(bottom: 10),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: openProperty,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox.square(
                          dimension: 64,
                          child: imageUrl.isEmpty
                              ? placeholder
                              : Image.network(
                                  imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => placeholder,
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title.isEmpty
                                  ? (inArabic ? 'عقار' : 'Property')
                                  : title,
                              style: theme.textTheme.titleMedium,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (area.isNotEmpty)
                              Text(
                                area,
                                style: theme.textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            if (price != null)
                              Text(
                                price,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colors.primary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: FilledButton.tonalIcon(
                  onPressed: openProperty,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(
                    inArabic ? 'عرض تفاصيل العقار' : 'View property details',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message {
  const _Message(
    this.text, {
    this.user = false,
    this.properties = const [],
    this.inArabic,
  });

  final String text;
  final bool user;
  final bool? inArabic;
  final List<AiSearchPropertyModel> properties;
}
