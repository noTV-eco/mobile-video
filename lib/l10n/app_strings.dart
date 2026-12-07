import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

/// Account-driven EN / DE localization for noTV Video.
class AppStrings {
  const AppStrings._(this.lang);

  final String lang;

  bool get isDe => lang == 'de';

  static String normalizeLang(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    if (lower.startsWith('de')) return 'de';
    if (lower.startsWith('en')) return 'en';
    final device = PlatformDispatcher.instance.locale.languageCode.toLowerCase();
    return device == 'de' ? 'de' : 'en';
  }

  factory AppStrings.forLanguage(String? language) => AppStrings._(normalizeLang(language));

  static AppStrings of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStringsScope>();
    return scope?.strings ?? AppStrings.forLanguage(null);
  }

  String tr(String key, [Map<String, String> params = const {}]) {
    final map = isDe ? deStrings : enStrings;
    var value = map[key] ?? enStrings[key] ?? key;
    for (final entry in params.entries) {
      value = value.replaceAll('{${entry.key}}', entry.value);
    }
    return value;
  }

  String segmentCategory(String category) {
    final key = 'segment_$category';
    final map = isDe ? deStrings : enStrings;
    return map[key] ?? category;
  }

  static const Map<String, String> enStrings = {
    'app_title': 'noTV Video',
    'sign_in_subtitle': 'Sign in with Noemt Account (account.noemt.dev)',
    'email': 'Email',
    'password': 'Password',
    'two_fa_code': '2FA Code',
    'two_fa_hint': 'Enter the 6-digit code from your authenticator app or a recovery code.',
    'verify_2fa': 'Verify 2FA',
    'sign_in': 'Sign In',
    'back_to_sign_in': 'Back to Sign In',
    'use_cookie_instead': 'Use noemt_sso session cookie instead',
    'cookie_label': 'noemt_sso cookie value',
    'connect_with_cookie': 'Connect with Cookie',
    'enter_email_password': 'Please enter your email and password.',
    'enter_2fa_code': 'Please enter your 2FA code.',
    'enter_cookie': 'Please paste a session cookie value.',
    'nav_home': 'Home',
    'nav_subscriptions': 'Subscriptions',
    'nav_search': 'Search',
    'nav_continue': 'Continue',
    'nav_account': 'Account',
    'load_more': 'Load more',
    'loading_more': 'Loading more…',
    'retry': 'Retry',
    'refresh': 'Refresh',
    'search_hint': 'Search videos…',
    'search_go': 'Search',
    'search_prompt': 'Search for videos, channels, or topics.',
    'empty_feed': 'No videos in your feed yet.',
    'empty_subscriptions': 'No subscription videos yet. Pull down to refresh.',
    'empty_search': 'No matching videos found.',
    'empty_continue': 'Videos you pause mid-way will appear here.',
    'remove_from_continue': 'Remove from Continue Watching',
    'removed_from_continue': 'Removed from Continue Watching',
    'take_over_from_tv': 'Playing on {device}',
    'take_over_action': 'Take over',
    'account_signed_in': 'Signed in',
    'account_language': 'Account language',
    'lang_en': 'English',
    'lang_de': 'German (Deutsch)',
    'sponsorblock_auto_skip': 'Auto-skip sponsor segments',
    'sponsorblock_subtitle': 'Skip sponsored intros, promos, and outros automatically',
    'device_label': 'Continuity device',
    'test_notification': 'Test notification',
    'notifications_enabled': 'Notifications are enabled',
    'sign_out': 'Sign out',
    'sign_out_confirm_title': 'Sign out?',
    'sign_out_confirm_body': 'You will need to sign in again to watch videos.',
    'cancel': 'Cancel',
    'playback_failed': 'Playback failed',
    'no_playable_stream': 'No playable stream returned',
    'live_badge': 'LIVE',
    'history_synced': 'History synced',
    'like': 'Like',
    'dislike': 'Dislike',
    'send_to_tv': 'Play on TV',
    'continue_on_tv': 'Continue on TV',
    'add_to_tv_queue': 'Queue on TV',
    'queue_next': 'Play next on TV',
    'queue_later': 'Add to TV queue',
    'queued_on_tv': 'Queued on {device}',
    'sent_to_tv': 'Handed off to {device}',
    'sent_to_tv_fallback': 'Opened on {device}',
    'send_to_tv_failed': 'Could not send to TV: {error}',
    'no_paired_tvs': 'No paired TVs found',
    'tv_online': 'online',
    'tv_offline': 'offline',
    'tv_handoff_hint': 'Continues at {time}',
    'tv_open_hint': 'Opens video on TV',
    'quality': 'Quality',
    'speed': 'Speed',
    'captions': 'Captions',
    'captions_on': 'Captions on',
    'captions_off': 'Captions off',
    'generating_captions': 'Generating Whisper captions & AI chapters…',
    'captions_ready': 'Captions ready',
    'captions_failed': 'Captions unavailable: {error}',
    'fullscreen': 'Fullscreen',
    'exit_fullscreen': 'Exit fullscreen',
    'tab_details': 'Overview',
    'tab_chapters': 'Chapters',
    'tab_transcript': 'Transcript',
    'tab_comments': 'Comments',
    'description': 'Description',
    'show_more': 'Show more',
    'show_less': 'Show less',
    'views_count': '{count} views',
    'chapters_heading': 'Chapters ({count})',
    'ai_chapters_badge': 'AI Chapters',
    'youtube_chapters_badge': 'Chapters',
    'no_chapters': 'No chapters yet. Generate Whisper captions to create AI chapters.',
    'generate_whisper': 'Generate Whisper captions & AI chapters',
    'regenerate_whisper': 'Regenerate with Whisper',
    'whisper_source': 'Whisper',
    'youtube_source': 'YouTube',
    'transcript_search_hint': 'Filter transcript…',
    'transcript_empty': 'No transcript loaded yet.',
    'transcript_empty_hint': 'Tap below to transcribe this video with Whisper and generate clickable AI chapters.',
    'transcript_tap_hint': 'Tap any line to jump directly to that moment.',
    'transcript_no_matches': 'No matching lines in transcript.',
    'comments_heading': 'Comments ({count})',
    'comments_sort_top': 'Top',
    'comments_sort_new': 'Newest',
    'comments_empty': 'No comments yet.',
    'add_comment_hint': 'Add a comment…',
    'reply_to_hint': 'Reply to {author}…',
    'post': 'Post',
    'reply': 'Reply',
    'replies_count': '{count} replies',
    'uploader_badge': 'Creator',
    'pinned_badge': 'Pinned',
    'comment_posted': 'Comment posted',
    'comment_failed': 'Could not post comment: {error}',
    'rating_failed': 'Could not update rating: {error}',
    'skipped_segment': 'Skipped {category}',
    'segment_sponsor': 'sponsor',
    'segment_selfpromo': 'self-promotion',
    'segment_intro': 'intro',
    'segment_outro': 'outro',
    'segment_interaction': 'reminder',
    'segment_preview': 'preview',
    'segment_filler': 'filler',
    'segment_music_offtopic': 'non-music',
    'new_from_channel': 'New from {channel}',
    'new_subscription_video': 'New subscription video',
    'session_expired': 'Session expired. Please sign in again.',
    'err_network': 'Could not reach media.noemt.dev. Check your connection.',
    'err_generic': 'Something went wrong ({error})',
  };

  static const Map<String, String> deStrings = {
    'app_title': 'noTV Video',
    'sign_in_subtitle': 'Mit Noemt-Konto anmelden (account.noemt.dev)',
    'email': 'E-Mail',
    'password': 'Passwort',
    'two_fa_code': '2FA-Code',
    'two_fa_hint': 'Gib den 6-stelligen Code aus deiner Authenticator-App oder einen Wiederherstellungscode ein.',
    'verify_2fa': '2FA bestätigen',
    'sign_in': 'Anmelden',
    'back_to_sign_in': 'Zurück zur Anmeldung',
    'use_cookie_instead': 'Stattdessen noemt_sso Sitzungs-Cookie verwenden',
    'cookie_label': 'noemt_sso Cookie-Wert',
    'connect_with_cookie': 'Mit Cookie verbinden',
    'enter_email_password': 'Bitte E-Mail und Passwort eingeben.',
    'enter_2fa_code': 'Bitte gib deinen 2FA-Code ein.',
    'enter_cookie': 'Bitte einen Sitzungs-Cookie einfügen.',
    'nav_home': 'Start',
    'nav_subscriptions': 'Abos',
    'nav_search': 'Suche',
    'nav_continue': 'Weiter',
    'nav_account': 'Konto',
    'load_more': 'Mehr laden',
    'loading_more': 'Lädt mehr…',
    'retry': 'Erneut versuchen',
    'refresh': 'Aktualisieren',
    'search_hint': 'Videos suchen…',
    'search_go': 'Suchen',
    'search_prompt': 'Suche nach Videos, Kanälen oder Themen.',
    'empty_feed': 'Noch keine Videos im Feed.',
    'empty_subscriptions': 'Noch keine Abo-Videos. Zum Aktualisieren nach unten ziehen.',
    'empty_search': 'Keine passenden Videos gefunden.',
    'empty_continue': 'Pausierte Videos erscheinen hier zum Weiterschauen.',
    'remove_from_continue': 'Aus Weiterschauen entfernen',
    'removed_from_continue': 'Aus Weiterschauen entfernt',
    'take_over_from_tv': 'Läuft auf {device}',
    'take_over_action': 'Übernehmen',
    'account_signed_in': 'Angemeldet',
    'account_language': 'Kontosprache',
    'lang_en': 'Englisch (English)',
    'lang_de': 'Deutsch',
    'sponsorblock_auto_skip': 'Sponsoren-Segmente überspringen',
    'sponsorblock_subtitle': 'Werbung, Intros, Eigenwerbung und Outros automatisch überspringen',
    'device_label': 'Continuity-Gerät',
    'test_notification': 'Test-Benachrichtigung',
    'notifications_enabled': 'Benachrichtigungen sind aktiviert',
    'sign_out': 'Abmelden',
    'sign_out_confirm_title': 'Abmelden?',
    'sign_out_confirm_body': 'Du musst dich erneut anmelden, um Videos anzusehen.',
    'cancel': 'Abbrechen',
    'playback_failed': 'Wiedergabe fehlgeschlagen',
    'no_playable_stream': 'Kein abspielbarer Stream erhalten',
    'live_badge': 'LIVE',
    'history_synced': 'Verlauf synchron',
    'like': 'Gefällt mir',
    'dislike': 'Gefällt mir nicht',
    'send_to_tv': 'Auf TV abspielen',
    'continue_on_tv': 'Auf TV weiter',
    'add_to_tv_queue': 'TV-Warteschlange',
    'queue_next': 'Als Nächstes auf TV',
    'queue_later': 'In TV-Warteschlange',
    'queued_on_tv': 'Auf {device} eingereiht',
    'sent_to_tv': 'An {device} übergeben',
    'sent_to_tv_fallback': 'Auf {device} geöffnet',
    'send_to_tv_failed': 'Übergabe an TV fehlgeschlagen: {error}',
    'no_paired_tvs': 'Keine gekoppelten Fernseher gefunden',
    'tv_online': 'online',
    'tv_offline': 'offline',
    'tv_handoff_hint': 'Weiter ab {time}',
    'tv_open_hint': 'Video auf TV öffnen',
    'quality': 'Qualität',
    'speed': 'Tempo',
    'captions': 'Untertitel',
    'captions_on': 'Untertitel an',
    'captions_off': 'Untertitel aus',
    'generating_captions': 'Erzeuge Whisper-Untertitel & KI-Kapitel…',
    'captions_ready': 'Untertitel bereit',
    'captions_failed': 'Untertitel nicht verfügbar: {error}',
    'fullscreen': 'Vollbild',
    'exit_fullscreen': 'Vollbild beenden',
    'tab_details': 'Übersicht',
    'tab_chapters': 'Kapitel',
    'tab_transcript': 'Transkript',
    'tab_comments': 'Kommentare',
    'description': 'Beschreibung',
    'show_more': 'Mehr anzeigen',
    'show_less': 'Weniger anzeigen',
    'views_count': '{count} Aufrufe',
    'chapters_heading': 'Kapitel ({count})',
    'ai_chapters_badge': 'KI-Kapitel',
    'youtube_chapters_badge': 'Kapitel',
    'no_chapters': 'Noch keine Kapitel. Erzeuge Whisper-Untertitel für automatische KI-Kapitel.',
    'generate_whisper': 'Whisper-Untertitel & KI-Kapitel erzeugen',
    'regenerate_whisper': 'Mit Whisper neu erzeugen',
    'whisper_source': 'Whisper',
    'youtube_source': 'YouTube',
    'transcript_search_hint': 'Transkript durchsuchen…',
    'transcript_empty': 'Noch kein Transkript geladen.',
    'transcript_empty_hint': 'Tippe unten, um das Video mit Whisper zu transkribieren und klickbare KI-Kapitel zu erstellen.',
    'transcript_tap_hint': 'Tippe auf eine Zeile, um direkt zu dieser Stelle zu springen.',
    'transcript_no_matches': 'Keine passenden Zeilen im Transkript.',
    'comments_heading': 'Kommentare ({count})',
    'comments_sort_top': 'Top',
    'comments_sort_new': 'Neueste',
    'comments_empty': 'Noch keine Kommentare.',
    'add_comment_hint': 'Kommentar schreiben…',
    'reply_to_hint': 'Antwort an {author}…',
    'post': 'Senden',
    'reply': 'Antworten',
    'replies_count': '{count} Antworten',
    'uploader_badge': 'Kanal',
    'pinned_badge': 'Angepinnt',
    'comment_posted': 'Kommentar gesendet',
    'comment_failed': 'Kommentar konnte nicht gesendet werden: {error}',
    'rating_failed': 'Bewertung fehlgeschlagen: {error}',
    'skipped_segment': '{category} übersprungen',
    'segment_sponsor': 'Sponsoring',
    'segment_selfpromo': 'Eigenwerbung',
    'segment_intro': 'Intro',
    'segment_outro': 'Outro',
    'segment_interaction': 'Hinweis',
    'segment_preview': 'Vorschau',
    'segment_filler': 'Füller',
    'segment_music_offtopic': 'Keine Musik',
    'new_from_channel': 'Neu von {channel}',
    'new_subscription_video': 'Neues Abo-Video',
    'session_expired': 'Sitzung abgelaufen. Bitte erneut anmelden.',
    'err_network': 'media.noemt.dev nicht erreichbar. Verbindung prüfen.',
    'err_generic': 'Ein Fehler ist aufgetreten ({error})',
  };
}

class AppStringsScope extends InheritedWidget {
  const AppStringsScope({super.key, required this.strings, required super.child});

  final AppStrings strings;

  @override
  bool updateShouldNotify(AppStringsScope oldWidget) => strings.lang != oldWidget.strings.lang;
}

String formatSeconds(num seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatCompactCount(int count, {bool isDe = false}) {
  if (count >= 1000000) {
    final v = (count / 1000000).toStringAsFixed(1);
    return isDe ? '${v.replaceAll('.', ',')} Mio.' : '${v}M';
  }
  if (count >= 1000) {
    final v = (count / 1000).toStringAsFixed(1);
    return isDe ? '${v.replaceAll('.', ',')} Tsd.' : '${v}K';
  }
  return '$count';
}
