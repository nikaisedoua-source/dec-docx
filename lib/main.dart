import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart' show Deflate;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:url_launcher/url_launcher.dart';

import 'brochure_page.dart';
import 'docx_builder.dart';
import 'cloud/cloud_models.dart';
import 'cloud/cloud_panel.dart';
import 'cloud/cloud_storage.dart';
import 'cloud/storage_gate.dart';
import 'office_bridge.dart';
import 'page_preview.dart';
import 'pdf_web_stub.dart' if (dart.library.js_interop) 'pdf_web.dart';
import 'ai_assistant.dart';
import 'sermon_reference.dart';
import 'french_consistency.dart';
import 'localized_issues.dart';
import 'verse_editor.dart';
import 'app_release_tools.dart';
import 'glass_surface.dart';
import 'release_seen_io.dart'
    if (dart.library.js_interop) 'release_seen_web.dart';
import 'drafts/draft_session.dart';
import 'drafts/draft_store.dart';
import 'drafts/draft_repository.dart';
import 'platform_design.dart';

enum DesignMode {
  edition,
  nocturne,
  system,
  aura;

  String get label => switch (this) {
    DesignMode.edition => 'Papier',
    DesignMode.nocturne => 'Cabine',
    DesignMode.system => 'Système',
    DesignMode.aura => 'Aura',
  };

  String get description => switch (this) {
    DesignMode.edition => 'Clair et sobre',
    DesignMode.nocturne => 'Sombre et reposant',
    DesignMode.system => 'Suit l’appareil',
    DesignMode.aura => 'Violet lumineux',
  };

  /// Mode réellement affiché : « Système » suit la luminosité de l'appareil.
  DesignMode resolve(Brightness platformBrightness) => this == DesignMode.system
      ? (platformBrightness == Brightness.dark
            ? DesignMode.nocturne
            : DesignMode.edition)
      : this;

  static DesignMode? fromName(String? name) {
    for (final mode in DesignMode.values) {
      if (mode.name == name) return mode;
    }
    return null;
  }
}

class DesignPalette {
  const DesignPalette({
    required this.background,
    required this.backgroundSecondary,
    required this.surface,
    required this.surfaceStrong,
    required this.accent,
    required this.accentSecondary,
    required this.accentText,
    required this.text,
    required this.mutedText,
    required this.input,
    required this.border,
    required this.line,
    required this.isDark,
    this.ok = const Color(0xFF1E7A4C),
    this.okSoft = const Color(0xFFE5F3EA),
    this.warn = const Color(0xFF9A5B00),
    this.warnSoft = const Color(0xFFFBF1DE),
    this.bad = const Color(0xFFC0322B),
    this.badSoft = const Color(0xFFFBE9E7),
  });

  final Color background;
  final Color backgroundSecondary;
  final Color surface;
  final Color surfaceStrong;
  final Color accent;
  final Color accentSecondary;
  final Color accentText;
  final Color text;
  final Color mutedText;
  final Color input;
  final Color border;

  /// Filet discret des cartes (plus léger que [border], réservé aux champs).
  final Color line;
  final bool isDark;
  final Color ok;
  final Color okSoft;
  final Color warn;
  final Color warnSoft;
  final Color bad;
  final Color badSoft;

  Color get inputText =>
      input.computeLuminance() > 0.5 ? const Color(0xFF1C1B18) : text;

  Color get inputHint => input.computeLuminance() > 0.5
      ? const Color(0xFF6B6860)
      : const Color(0xFFA3A094);

  static DesignPalette forMode(
    DesignMode mode, {
    required PlatformDesign platformDesign,
    Brightness platformBrightness = Brightness.light,
  }) => switch (mode.resolve(platformBrightness)) {
    DesignMode.aura => const DesignPalette(
      background: Color(0xFF26005E),
      backgroundSecondary: Color(0xFF8A087D),
      surface: Color(0x6626004F),
      surfaceStrong: Color(0xFF4B176F),
      accent: Color(0xFFE13DE7),
      accentSecondary: Color(0xFF7A35E8),
      // Texte sombre sur le rose : contraste 6 : 1 (le blanc n'atteignait pas 3 : 1).
      accentText: Color(0xFF1E0040),
      text: Colors.white,
      mutedText: Color(0xFFD7C4E7),
      input: Color(0xFFF9F8FC),
      border: Color(0x44FFFFFF),
      line: Color(0x33FFFFFF),
      isDark: true,
    ),
    DesignMode.nocturne => const DesignPalette(
      background: Color(0xFF141412),
      backgroundSecondary: Color(0xFF0F0F0E),
      surface: Color(0xFF1C1C1A),
      surfaceStrong: Color(0xFF1C1C1A),
      accent: Color(0xFFB79CFF),
      accentSecondary: Color(0xFF8B6BD0),
      accentText: Color(0xFF141412),
      text: Color(0xFFEFEDE6),
      mutedText: Color(0xFFA3A094),
      input: Color(0xFF161614),
      border: Color(0xFF3E3C37),
      line: Color(0xFF2E2D29),
      isDark: true,
      ok: Color(0xFF5BC98B),
      okSoft: Color(0xFF18291F),
      warn: Color(0xFFE8B34B),
      warnSoft: Color(0xFF2E2617),
      bad: Color(0xFFFF7A70),
      badSoft: Color(0xFF331C1A),
    ),
    _ => const DesignPalette(
      background: Color(0xFFF6F5F1),
      backgroundSecondary: Color(0xFFEFEDE7),
      surface: Color(0xFFFFFFFF),
      surfaceStrong: Color(0xFFFFFFFF),
      accent: Color(0xFF6D28D9),
      accentSecondary: Color(0xFF5B21B6),
      accentText: Colors.white,
      text: Color(0xFF1C1B18),
      mutedText: Color(0xFF6B6860),
      input: Color(0xFFFFFFFF),
      border: Color(0xFFCFCBC0),
      line: Color(0xFFE3E0D8),
      isDark: false,
    ),
  };
}

const _appName = 'DEC DOCX';
const _appVersion = '1.9.22';
const _updateManifestUrl = String.fromEnvironment(
  'DEC_DOCX_UPDATE_MANIFEST_URL',
  defaultValue: 'https://nikaisedoua-source.github.io/dec-docx/update.json',
);
// Syncfusion Flutter 18.3+ no longer exposes license-key registration.
// https://help.syncfusion.com/flutter/licensing/overview
void main() {
  runApp(const DocxGeneratorApp());
}

enum AppLanguage {
  fr('🇫🇷 FR'),
  en('🇬🇧 EN'),
  es('🇪🇸 ES'),
  pt('🇵🇹 PT');

  const AppLanguage(this.label);

  final String label;
}

class KacouLanguage {
  const KacouLanguage(this.name);

  final String name;
}

const _kacouLanguages = <KacouLanguage>[
  KacouLanguage('francais'),
  KacouLanguage('anglais'),
  KacouLanguage('espagnol'),
  KacouLanguage('portugais'),
  KacouLanguage('allemand'),
  KacouLanguage('russe'),
  KacouLanguage('italien'),
  KacouLanguage('attie'),
  KacouLanguage('agni'),
  KacouLanguage('wan'),
  KacouLanguage('yemba'),
  KacouLanguage('fon'),
  KacouLanguage('kikongo'),
  KacouLanguage('gouin'),
  KacouLanguage('moore'),
  KacouLanguage('bambara'),
  KacouLanguage('chinois'),
];

class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  String get appTitle => _appName;
  String get workspaceEyebrow => _text(
    'ATELIER DOCUMENTAIRE',
    'DOCUMENT WORKSPACE',
    'ESPACIO DOCUMENTAL',
    'ESPAÇO DOCUMENTAL',
  );
  String get workspaceTitle => _text(
    'Préparez votre chapitre pour Word.',
    'Prepare your chapter for Word.',
    'Prepare su capítulo para Word.',
    'Prepare seu capítulo para o Word.',
  );
  String get workspaceDescription => _text(
    'Rassemblez le texte, les informations du chapitre et les contrôles dans un document prêt à relire.',
    'Bring the text, chapter details, and checks together in a document ready for review.',
    'Reúna el texto, los datos del capítulo y las comprobaciones en un documento listo para revisar.',
    'Reúna o texto, os dados do capítulo e as verificações em um documento pronto para revisão.',
  );
  String get assistant => _text(
    'Assistant de contrôle',
    'Review assistant',
    'Asistente de revisión',
    'Assistente de revisão',
  );
  String get assistantDescription => _text(
    'Analyse locale facultative : l’assistant ne modifie jamais ton texte.',
    'Optional local review: the assistant never edits your text.',
    'Revisión local opcional: el asistente nunca edita tu texto.',
    'Revisão local opcional: o assistente nunca edita seu texto.',
  );
  String get assistantRun => _text(
    'Analyser le chapitre',
    'Review chapter',
    'Analizar capítulo',
    'Analisar capítulo',
  );
  String get assistantSetup => _text(
    'Nécessite Ollama + gemma3:4b sur cet ordinateur.',
    'Requires Ollama + gemma3:4b on this computer.',
    'Requiere Ollama + gemma3:4b en este equipo.',
    'Requer Ollama + gemma3:4b neste computador.',
  );
  String get issues => _text(
    'Index des contrôles',
    'Validation index',
    'Índice de validación',
    'Índice de validação',
  );
  String get openInWord => _text(
    'Ouvrir dans Word',
    'Open in Word',
    'Abrir en Word',
    'Abrir no Word',
  );
  String get shareDocument => _text(
    'Partager vers une application',
    'Share to another app',
    'Compartir con otra aplicación',
    'Compartilhar com outro aplicativo',
  );
  String get downloadForWord => _text(
    'Télécharger pour Word',
    'Download for Word',
    'Descargar para Word',
    'Baixar para Word',
  );
  String get wordAddIn => _text(
    'Complément Microsoft Word',
    'Microsoft Word add-in',
    'Complemento de Microsoft Word',
    'Suplemento do Microsoft Word',
  );
  String get browserExtension => _text(
    'Extension pour navigateurs',
    'Browser extension',
    'Extensión para navegadores',
    'Extensão para navegadores',
  );
  String get shareAndWord => _text(
    'Partager & Microsoft Word',
    'Share & Microsoft Word',
    'Compartir y Microsoft Word',
    'Compartilhar e Microsoft Word',
  );
  String get shareAndWordDescription => _text(
    'Envoyez le Word vers une autre application, téléchargez-le ou installez le panneau DEC DOCX dans Word.',
    'Send the Word file to another app, download it, or install the DEC DOCX pane in Word.',
    'Envíe el archivo Word a otra aplicación, descárguelo o instale el panel DEC DOCX en Word.',
    'Envie o arquivo Word para outro aplicativo, baixe-o ou instale o painel DEC DOCX no Word.',
  );
  String get openFolder =>
      _text('Ouvrir le dossier', 'Open folder', 'Abrir carpeta', 'Abrir pasta');
  String get personName => _text(
    'Personne ou groupe',
    'Person or group',
    'Persona o grupo',
    'Pessoa ou grupo',
  );
  String get personNameHint => _text(
    'Exemple : Jean, équipe Chine...',
    'Example: Jean, China team...',
    'Ejemplo: Juan, equipo chino...',
    'Exemplo: João, equipe chinesa...',
  );
  String get localLibrary => _text(
    'Bibliothèque locale',
    'Local library',
    'Biblioteca local',
    'Biblioteca local',
  );
  String get localLibraryDescription => _text(
    'Une copie est conservée par langue et par personne sur cet appareil.',
    'A copy is kept by language and person on this device.',
    'Se conserva una copia por idioma y persona en este dispositivo.',
    'Uma cópia é guardada por idioma e pessoa neste dispositivo.',
  );
  String savedInLibrary(String path) => _text(
    'Copie conservée dans $path',
    'Copy saved in $path',
    'Copia guardada en $path',
    'Cópia guardada em $path',
  );
  String get chineseStructureTitle => _text(
    'Format chinois actif',
    'Chinese format active',
    'Formato chino activo',
    'Formato chinês ativo',
  );
  String get chineseStructureDescription => _text(
    'Chaque verset réunit le texte chinois et sa transcription pinyin, présentée juste en dessous. Les numéros pinyin sont vérifiés ; les titres de partie restent séparés et en gras.',
    'Each verse groups Chinese text with its pinyin transcription directly below. Pinyin numbers are checked; section headings stay separate and bold.',
    'Cada versículo reúne el texto chino y su pinyin justo debajo. Se verifican los números pinyin; los títulos quedan separados y en negrita.',
    'Cada versículo reúne o texto chinês e o pinyin logo abaixo. Os números pinyin são verificados; os títulos ficam separados e em negrito.',
  );
  String get openDocumentFailed => _text(
    'Impossible d’ouvrir le document avec l’application associée.',
    'Could not open the document with the associated app.',
    'No se pudo abrir el documento con la aplicación asociada.',
    'Não foi possível abrir o documento com o aplicativo associado.',
  );
  String get optionalDetails => _text(
    'Sous-titre et chapitres similaires',
    'Subtitle and similar chapters',
    'Subtítulo y capítulos similares',
    'Subtítulo e capítulos semelhantes',
  );
  String get importLink => _text(
    'Importer depuis un lien',
    'Import from a link',
    'Importar desde un enlace',
    'Importar de um link',
  );
  String get chooseLanguage => _text(
    'Choisir une langue',
    'Choose a language',
    'Elegir un idioma',
    'Escolher um idioma',
  );
  String documentLanguageLabel(KacouLanguage language) {
    const french = <String, String>{
      'francais': 'français',
      'anglais': 'anglais',
      'espagnol': 'espagnol',
      'portugais': 'portugais',
      'allemand': 'allemand',
      'russe': 'russe',
      'italien': 'italien',
      'attie': 'attié',
      'agni': 'agni',
      'wan': 'wan',
      'yemba': 'yemba',
      'fon': 'fon',
      'kikongo': 'kikongo',
      'gouin': 'gouin',
      'moore': 'mooré',
      'bambara': 'bambara',
      'chinois': 'chinois',
    };
    const english = <String, String>{
      'francais': 'French',
      'anglais': 'English',
      'espagnol': 'Spanish',
      'portugais': 'Portuguese',
      'allemand': 'German',
      'russe': 'Russian',
      'italien': 'Italian',
      'attie': 'Attié',
      'agni': 'Agni',
      'wan': 'Wan',
      'yemba': 'Yemba',
      'fon': 'Fon',
      'kikongo': 'Kikongo',
      'gouin': 'Gouin',
      'moore': 'Mooré',
      'bambara': 'Bambara',
      'chinois': 'Chinese',
    };
    const spanish = <String, String>{
      'francais': 'francés',
      'anglais': 'inglés',
      'espagnol': 'español',
      'portugais': 'portugués',
      'allemand': 'alemán',
      'russe': 'ruso',
      'italien': 'italiano',
      'attie': 'attié',
      'agni': 'agni',
      'wan': 'wan',
      'yemba': 'yemba',
      'fon': 'fon',
      'kikongo': 'kikongo',
      'gouin': 'gouin',
      'moore': 'moore',
      'bambara': 'bambara',
      'chinois': 'chino',
    };
    const portuguese = <String, String>{
      'francais': 'francês',
      'anglais': 'inglês',
      'espagnol': 'espanhol',
      'portugais': 'português',
      'allemand': 'alemão',
      'russe': 'russo',
      'italien': 'italiano',
      'attie': 'attié',
      'agni': 'agni',
      'wan': 'wan',
      'yemba': 'yemba',
      'fon': 'fon',
      'kikongo': 'kikongo',
      'gouin': 'gouin',
      'moore': 'more',
      'bambara': 'bambara',
      'chinois': 'chinês',
    };
    final labels = switch (this.language) {
      AppLanguage.fr => french,
      AppLanguage.en => english,
      AppLanguage.es => spanish,
      AppLanguage.pt => portuguese,
    };
    return labels[language.name] ?? language.name;
  }

  String get tagline => _text(
    'Corrige les DOCX mal formés sans inventer de versets',
    'Repairs malformed DOCX without inventing verses',
    'Corrige DOCX mal formados sin inventar versículos',
    'Corrige DOCX mal formatados sem inventar versículos',
  );
  String get versionLabel => _text(
    'Version $_appVersion',
    'Version $_appVersion',
    'Versión $_appVersion',
    'Versão $_appVersion',
  );
  String get clear => _text('Vider', 'Clear', 'Limpiar', 'Limpar');
  String get freshBadge => _text(
    'NOUVELLE APP - installation propre',
    'NEW APP - clean install',
    'NUEVA APP - instalación limpia',
    'NOVO APP - instalação limpa',
  );
  String get workflowTips => _text(
    '1. Entre le titre du chapitre.\n2. Choisis ou écris la langue du document.\n3. Les concordances restent en place et seront en vert ; les chapitres similaires finaux seront en bleu.',
    '1. Enter the chapter title.\n2. Choose or type the document language.\n3. Concordances stay in place and will be green; final similar chapters will be blue.',
    '1. Introduce el título del capítulo.\n2. Elige o escribe el idioma del documento.\n3. Las concordancias permanecen en su lugar y aparecerán en verde; los capítulos similares finales aparecerán en azul.',
    '1. Informe o título do capítulo.\n2. Escolha ou escreva o idioma do documento.\n3. As concordâncias permanecem no lugar e aparecerão em verde; os capítulos semelhantes finais aparecerão em azul.',
  );
  String get inputTitle => _text(
    'Contenu du chapitre',
    'Chapter content',
    'Contenido del capítulo',
    'Conteúdo do capítulo',
  );
  String get chapterDetails => _text(
    'Informations du chapitre',
    'Chapter details',
    'Información del capítulo',
    'Informações do capítulo',
  );
  String get chapterDetailsDescription => _text(
    'Renseigne les informations qui apparaîtront dans le document final.',
    'Enter the information that will appear in the final document.',
    'Introduce la información que aparecerá en el documento final.',
    'Informe os dados que aparecerão no documento final.',
  );
  String get contentDescription => _text(
    'Colle le texte ou importe un fichier existant.',
    'Paste the text or import an existing file.',
    'Pega el texto o importa un archivo existente.',
    'Cole o texto ou importe um arquivo existente.',
  );
  String get exportDescription => _text(
    'Vérifie le nom puis génère ton document.',
    'Check the name, then generate your document.',
    'Comprueba el nombre y genera tu documento.',
    'Confira o nome e gere seu documento.',
  );
  String get inputHint => _text(
    'Colle le texte déjà traduit dans la langue du document, y compris ses sous-titres. DEC DOCX ne traduit pas les sous-titres. Les numéros seuls seront rattachés au texte suivant ; un verset manquant reste une erreur.',
    'Paste the text already translated into the document language, including its subtitles. DEC DOCX does not translate subtitles. Standalone numbers are attached to the next text; a missing verse remains an error.',
    'Pega el texto ya traducido al idioma del documento, incluidos sus subtítulos. DEC DOCX no traduce los subtítulos. Los números aislados se unen al texto siguiente; un versículo faltante sigue siendo un error.',
    'Cole o texto já traduzido para o idioma do documento, incluindo seus subtítulos. O DEC DOCX não traduz os subtítulos. Números isolados são ligados ao texto seguinte; a ausência de um versículo continua sendo um erro.',
  );
  String get chapterTitle => _text(
    'Titre du chapitre',
    'Chapter title',
    'Título del capítulo',
    'Título do capítulo',
  );
  String get chapterTitleHint => _text(
    'KACOU 1 : C’est ici la voix de Matthieu 25 :6',
    'KACOU 1: This is the voice of Matthew 25:6',
    'KACOU 1: Aquí está la voz de Mateo 25:6',
    'KACOU 1: Aqui está a voz de Mateus 25:6',
  );
  String get chapterTitleLowercaseHelp => _text(
    'Écris le titre normalement, pas tout en majuscules. Les débuts de phrase et les noms propres peuvent avoir une majuscule.',
    'Use normal capitalization, not all caps. Sentences and proper names may start with a capital letter.',
    'Usa mayúsculas normales, no todo en mayúsculas. Las frases y los nombres propios pueden empezar con mayúscula.',
    'Use maiúsculas normalmente; não escreva tudo em maiúsculas. Frases e nomes próprios podem começar com maiúscula.',
  );
  String get subtitle => _text(
    'Sous-titre optionnel',
    'Optional subtitle',
    'Subtítulo opcional',
    'Subtítulo opcional',
  );
  String get subtitleHint => _text(
    'Saisis manuellement le sous-titre dans la langue du document. L’application ne le traduit pas. Laisse vide s’il n’y en a pas ; sinon, il sera ajouté en italique.',
    'Enter the subtitle manually in the document language. The app does not translate it. Leave empty if there is no subtitle; otherwise, it will be added in italics.',
    'Escribe manualmente el subtítulo en el idioma del documento. La aplicación no lo traduce. Déjalo vacío si no hay subtítulo; de lo contrario, se añadirá en cursiva.',
    'Digite manualmente o subtítulo no idioma do documento. O aplicativo não o traduz. Deixe vazio se não houver subtítulo; caso contrário, ele será acrescentado em itálico.',
  );
  String get similarChapters => _text(
    'Chapitres similaires finaux',
    'Final similar chapters',
    'Capítulos similares finales',
    'Capítulos semelhantes finais',
  );
  String get similarChaptersHint => _text(
    'Uniquement le bloc final du texte. Il sera ajouté en bleu et en italique à la fin du dernier paragraphe.',
    'Only the final block of the text. It will be added in blue italic at the end of the last paragraph.',
    'Solo el bloque final del texto. Se añadirá en azul y cursiva al final del último párrafo.',
    'Somente o bloco final do texto. Ele será acrescentado em azul e itálico ao final do último parágrafo.',
  );
  String get siteLanguage => _text(
    'Langue du site',
    'Site language',
    'Idioma del sitio',
    'Idioma do site',
  );
  String get documentLanguage => _text(
    'Langue du document',
    'Document language',
    'Idioma del documento',
    'Idioma do documento',
  );
  String get documentLanguageHint => _text(
    'Exemple : russe, allemand, chinois...',
    'Example: Russian, German, Chinese...',
    'Ejemplo: ruso, alemán, chino...',
    'Exemplo: russo, alemão, chinês...',
  );
  String get fileNameRule => _text(
    'Nom automatique : KACOU <numéro> <langue>.docx',
    'Automatic name: KACOU <number> <language>.docx',
    'Nombre automático: KACOU <número> <idioma>.docx',
    'Nome automático: KACOU <número> <idioma>.docx',
  );
  String get addFiles => _text(
    'Importer un fichier',
    'Import a file',
    'Importar un archivo',
    'Importar um arquivo',
  );
  String get pdfReadFailed => _text(
    'PDF illisible : utilise un PDF contenant du texte sélectionnable ou convertis le fichier en TXT.',
    'Unreadable PDF: use a PDF with selectable text or convert the file to TXT.',
    'PDF ilegible: usa un PDF con texto seleccionable o convierte el archivo a TXT.',
    'PDF ilegível: use um PDF com texto selecionável ou converta o arquivo para TXT.',
  );
  String get download =>
      _text('Téléchargement', 'Download', 'Descarga', 'Download');
  String get downloadButton =>
      _text('Télécharger', 'Download', 'Descargar', 'Baixar');
  String get urlLabel =>
      _text('Lien du texte', 'Text URL', 'URL del texto', 'URL do texto');
  String get output => _text('Sortie', 'Output', 'Salida', 'Saída');
  String get fileName => _text(
    'Nom du fichier',
    'File name',
    'Nombre del archivo',
    'Nome do arquivo',
  );
  String get generate => _text(
    'Corriger et générer',
    'Repair and generate',
    'Reparar y generar',
    'Reparar e gerar',
  );
  String get checkFormat => _text(
    'Vérifier le format',
    'Check format',
    'Verificar formato',
    'Verificar formato',
  );
  String get sources => _text(
    'Fichiers ajoutés',
    'Added files',
    'Archivos agregados',
    'Arquivos adicionados',
  );
  String get noSources => _text(
    'Aucun fichier ajouté.',
    'No file added.',
    'No se ha añadido ningún archivo.',
    'Nenhum arquivo adicionado.',
  );
  String get remove => _text('Retirer', 'Remove', 'Quitar', 'Remover');
  String get importedFilesEditorTitle => _text(
    'Modifier les fichiers importés',
    'Edit imported files',
    'Editar archivos importados',
    'Editar arquivos importados',
  );
  String get importedFilesEditorDescription => _text(
    'Chaque fichier reste séparé : modifie un verset, supprime-le ou corrige son texte avant la génération.',
    'Each file stays separate: edit, delete, or correct a verse before generating the document.',
    'Cada archivo permanece separado: edita, elimina o corrige un versículo antes de generar el documento.',
    'Cada arquivo permanece separado: edite, exclua ou corrija um versículo antes de gerar o documento.',
  );
  String get footer => _text(
    'DEC DOCX $_appVersion : comparaison avec le chapitre français quand la référence est disponible. Si elle manque, la génération locale demande confirmation.',
    'DEC DOCX $_appVersion: French comparison runs when the reference is available. If it is missing, local generation asks for confirmation.',
    'DEC DOCX $_appVersion: comparación francesa cuando la referencia está disponible. Si falta, la generación local pide confirmación.',
    'DEC DOCX $_appVersion: comparação francesa quando a referência está disponível. Se faltar, a geração local pede confirmação.',
  );
  String get noInput => _text(
    'Ajoute un texte ou au moins un fichier.',
    'Add text or at least one file.',
    'Agrega un texto o al menos un archivo.',
    'Adicione um texto ou pelo menos um arquivo.',
  );
  String get invalidUrl => _text(
    'Entre une adresse web valide.',
    'Enter a valid web address.',
    'Introduce una dirección web válida.',
    'Informe um endereço web válido.',
  );
  String get unreadableFile => _text(
    'Aucun fichier lisible.',
    'No readable file.',
    'Ningún archivo legible.',
    'Nenhum arquivo legível.',
  );
  String filesAdded(int count) => _text(
    '$count fichier(s) ajouté(s) et préparé(s) par Fresh.',
    '$count file(s) added and prepared by Fresh.',
    '$count archivo(s) agregado(s) y preparado(s) por Fresh.',
    '$count arquivo(s) adicionado(s) e preparado(s) pelo Fresh.',
  );
  String formatReady(int paragraphs) => _text(
    'Format OK : $paragraphs paragraphe(s) numéroté(s) détecté(s). Aucun verset n’a été ajouté.',
    'Format OK: $paragraphs numbered paragraph(s) detected. No verse was added.',
    'Formato OK: $paragraphs párrafo(s) numerado(s) detectado(s). No se añadió ningún versículo.',
    'Formato OK: $paragraphs parágrafo(s) numerado(s) detectado(s). Nenhum versículo foi adicionado.',
  );
  String downloaded(Uri uri) => _text(
    'Texte téléchargé depuis $uri.',
    'Text downloaded from $uri.',
    'Texto descargado desde $uri.',
    'Texto baixado de $uri.',
  );
  String downloadFailed(Object error) => _text(
    'Téléchargement impossible : ${technicalError(error)}',
    'Download failed: ${technicalError(error)}',
    'No se pudo descargar: ${technicalError(error)}',
    'Não foi possível baixar: ${technicalError(error)}',
  );
  String validationErrors(List<String> errors) => _text(
    'Correction nécessaire avant génération :\n${errors.map((error) => localizeIssue(error, 'fr')).join('\n')}',
    'Correction required before generation:\n${errors.map((error) => localizeIssue(error, 'en')).join('\n')}',
    'Corrección necesaria antes de generar:\n${errors.map((error) => localizeIssue(error, 'es')).join('\n')}',
    'Correção necessária antes de gerar:\n${errors.map((error) => localizeIssue(error, 'pt')).join('\n')}',
  );
  String issue(String value) => localizeIssue(value, language.name);
  String technicalError(Object value) =>
      localizeTechnicalError(value, language.name);
  String referenceUnavailable(int chapter, Object error) => _text(
    '[FR-UNAVAILABLE] La référence française de Kacou $chapter est inaccessible (${technicalError(error)}). Vérifie ta connexion puis relance la génération pour contrôler les dates des sous-titres et la numérotation.',
    '[FR-UNAVAILABLE] The French reference for Kacou $chapter is unavailable (${technicalError(error)}). Check your connection and run generation again to verify subtitle dates and numbering.',
    '[FR-UNAVAILABLE] La referencia francesa de Kacou $chapter no está disponible (${technicalError(error)}). Comprueba la conexión y vuelve a generar el documento para verificar las fechas de los subtítulos y la numeración.',
    '[FR-UNAVAILABLE] A referência francesa de Kacou $chapter está indisponível (${technicalError(error)}). Verifique a conexão e gere novamente o documento para conferir as datas dos subtítulos e a numeração.',
  );
  String get referenceUnavailableTitle => _text(
    'Référence française indisponible',
    'French reference unavailable',
    'Referencia francesa no disponible',
    'Referência francesa indisponível',
  );
  String localOnlyConfirmation(int chapter, int paragraphCount) => _text(
    'La référence française de Kacou $chapter ne répond pas. Le contrôle local a détecté $paragraphCount paragraphes numérotés, mais ne peut pas vérifier leur nombre ni les dates des sous-titres avec le français. Générer quand même le document sans cette comparaison ?',
    'The French reference for Kacou $chapter is unavailable. Local checks found $paragraphCount numbered paragraphs, but cannot verify their count or subtitle dates against the French text. Generate the document without that comparison anyway?',
    'La referencia francesa de Kacou $chapter no está disponible. La comprobación local encontró $paragraphCount párrafos numerados, pero no puede verificar su cantidad ni las fechas de los subtítulos con el francés. ¿Generar el documento sin esa comparación?',
    'A referência francesa de Kacou $chapter não está disponível. A verificação local encontrou $paragraphCount parágrafos numerados, mas não pode conferir a quantidade nem as datas dos subtítulos com o francês. Gerar o documento sem essa comparação mesmo assim?',
  );
  String get cancel => _text('Annuler', 'Cancel', 'Cancelar', 'Cancelar');
  String get generateWithoutComparison => _text(
    'Générer sans comparer',
    'Generate without comparison',
    'Generar sin comparar',
    'Gerar sem comparar',
  );
  String localOnlyGenerationNotice(int chapter, int paragraphCount) => _text(
    'Généré avec les contrôles locaux : Kacou $chapter, $paragraphCount paragraphe(s). La comparaison française et le contrôle des dates ne sont pas effectués.',
    'Generated with local checks: Kacou $chapter, $paragraphCount paragraph(s). French comparison and date checks were not performed.',
    'Generado con controles locales: Kacou $chapter, $paragraphCount párrafo(s). No se realizaron la comparación francesa ni la comprobación de fechas.',
    'Gerado com verificações locais: Kacou $chapter, $paragraphCount parágrafo(s). A comparação francesa e a verificação das datas não foram realizadas.',
  );
  String get subtitleDatesVerified => _text(
    'Dates des sous-titres vérifiées avec le français.',
    'Subtitle dates checked against the French reference.',
    'Fechas de los subtítulos comprobadas con la referencia francesa.',
    'Datas dos subtítulos verificadas com a referência francesa.',
  );
  String get referencesPreserved => _text(
    'Références [Kc…] conservées telles que saisies.',
    'References [Kc…] preserved as entered.',
    'Referencias [Kc…] conservadas tal como se introdujeron.',
    'Referências [Kc…] preservadas como foram inseridas.',
  );
  String libraryLocation(String path) => _text(
    'Bibliothèque locale / $path',
    'Local library / $path',
    'Biblioteca local / $path',
    'Biblioteca local / $path',
  );
  String synchronizedCopy(String provider, String path) => _text(
    'Copie locale enregistrée · copie écrite dans le dossier $provider / $path',
    'Local copy saved · copy written to the $provider folder / $path',
    'Copia local guardada · copia escrita en la carpeta $provider / $path',
    'Cópia local salva · cópia gravada na pasta $provider / $path',
  );
  String get folderCopyUnconfirmed => _text(
    'Bibliothèque locale · copie dans le dossier non confirmée',
    'Local library · folder copy not confirmed',
    'Biblioteca local · copia en la carpeta sin confirmar',
    'Biblioteca local · cópia na pasta não confirmada',
  );
  String get languageRequired => _text(
    'Langue obligatoire : choisis une langue du site ou écris-la manuellement pour nommer correctement le fichier.',
    'Language required: choose a site language or type it manually so the file can be named correctly.',
    'Idioma obligatorio: elige un idioma del sitio o escríbelo manualmente para nombrar correctamente el archivo.',
    'Idioma obrigatório: escolha um idioma do site ou escreva-o manualmente para nomear corretamente o arquivo.',
  );
  String updateAvailable({required String version, required String message}) =>
      _text(
        'Mise à jour disponible : DEC DOCX $version\n$message',
        'Update available: DEC DOCX $version\n$message',
        'Actualización disponible: DEC DOCX $version\n$message',
        'Atualização disponível: DEC DOCX $version\n$message',
      );
  String get updateNow =>
      _text('Mettre à jour', 'Update', 'Actualizar', 'Atualizar');
  String get updateDownloadFailed => _text(
    'Impossible d’ouvrir le téléchargement de la mise à jour.',
    'Unable to open the update download.',
    'No se pudo abrir la descarga de la actualización.',
    'Não foi possível abrir o download da atualização.',
  );
  String similarChaptersOnlineMissing(String similarChapters) => _text(
    'Chapitres similaires détectés en ligne : $similarChapters\nAjoute ce bloc dans « Chapitres similaires finaux » avant de générer.',
    'Similar chapters found online: $similarChapters\nAdd this block in "Final similar chapters" before generating.',
    'Capítulos similares detectados en línea: $similarChapters\nAñade este bloque en «Capítulos similares finales» antes de generar.',
    'Capítulos semelhantes encontrados online: $similarChapters\nAdicione este bloco em “Capítulos semelhantes finais” antes de gerar.',
  );
  String get comparingReference => _text(
    'Comparaison avec la version française du site www.philippekacou.org...',
    'Comparing with the French version on www.philippekacou.org...',
    'Comparando con la versión francesa de www.philippekacou.org...',
    'Comparando com a versão francesa de www.philippekacou.org...',
  );
  String referenceTitleNumberMissing() => _text(
    'Titre du chapitre : le numéro Kacou est introuvable. Mets un titre comme « KACOU 1 : ... » pour permettre la comparaison avec le site.',
    'Chapter title: the Kacou number is missing. Use a title like "KACOU 1: ...", otherwise site comparison is impossible.',
    'Título del capítulo: falta el número Kacou. Usa un título como «KACOU 1: ...» para poder compararlo con el sitio.',
    'Título do capítulo: falta o número Kacou. Use um título como “KACOU 1: ...” para permitir a comparação com o site.',
  );
  String referenceFetchFailed(int chapter, Object error) => _text(
    'Mode hors connexion : la comparaison en ligne de Kacou $chapter a été ignorée (${technicalError(error)}). Le document a été généré avec les contrôles locaux.',
    'Offline mode: online comparison for Kacou $chapter was skipped (${technicalError(error)}). The document was generated with local checks.',
    'Modo sin conexión: se omitió la comparación en línea de Kacou $chapter (${technicalError(error)}). El documento se generó con las comprobaciones locales.',
    'Modo offline: a comparação online de Kacou $chapter foi ignorada (${technicalError(error)}). O documento foi gerado com as verificações locais.',
  );
  String paragraphCountMismatch({
    required int chapter,
    required int localCount,
    required int referenceCount,
  }) {
    final gap = (referenceCount - localCount).abs();
    final frAction = localCount < referenceCount
        ? 'Il manque $gap paragraphe(s). Ajoute les paragraphes manquants dans le texte ou les fichiers importés.'
        : 'Il y a $gap paragraphe(s) en trop. Retire les paragraphes en trop ou vérifie les numéros.';
    final enAction = localCount < referenceCount
        ? '$gap paragraph(s) are missing. Add them to the text or imported files.'
        : '$gap extra paragraph(s) were found. Remove the extra paragraphs or check the numbers.';
    final esAction = localCount < referenceCount
        ? 'Faltan $gap párrafo(s). Añádelos al texto o a los archivos importados.'
        : 'Hay $gap párrafo(s) de más. Elimina los párrafos sobrantes o revisa los números.';
    final ptAction = localCount < referenceCount
        ? 'Faltam $gap parágrafo(s). Adicione-os ao texto ou aos arquivos importados.'
        : 'Há $gap parágrafo(s) a mais. Remova os parágrafos excedentes ou confira os números.';

    return _text(
      'Comparaison avec le site : ton texte Kacou $chapter contient $localCount paragraphe(s), mais le chapitre français du site en contient $referenceCount. $frAction Vérifie aussi que le titre indique le bon numéro Kacou.',
      'Site comparison: your Kacou $chapter text has $localCount paragraph(s), but the French chapter on the site has $referenceCount. $enAction Also check that the title has the right Kacou number.',
      'Comparación con el sitio: tu texto Kacou $chapter contiene $localCount párrafo(s), pero el capítulo francés del sitio contiene $referenceCount. $esAction Comprueba también que el título indique el número Kacou correcto.',
      'Comparação com o site: seu texto Kacou $chapter contém $localCount parágrafo(s), mas o capítulo francês do site contém $referenceCount. $ptAction Confira também se o título indica o número Kacou correto.',
    );
  }

  String referenceOk({
    required int chapter,
    required int paragraphCount,
  }) => _text(
    'Comparaison réussie : Kacou $chapter contient $paragraphCount paragraphe(s), comme la version française du site.',
    'Comparison OK: Kacou $chapter has $paragraphCount paragraph(s), like the French version on the site.',
    'Comparación correcta: Kacou $chapter contiene $paragraphCount párrafo(s), como la versión francesa del sitio.',
    'Comparação concluída: Kacou $chapter contém $paragraphCount parágrafo(s), como a versão francesa do site.',
  );
  String localChecksOk({
    required int chapter,
    required int paragraphCount,
  }) => _text(
    'Contrôle local réussi : Kacou $chapter contient $paragraphCount paragraphe(s). La comparaison en ligne est disponible lorsque la connexion Internet fonctionne.',
    'Local check OK: Kacou $chapter has $paragraphCount paragraph(s). Online comparison is available without a fixed limit when internet works.',
    'Comprobación local correcta: Kacou $chapter contiene $paragraphCount párrafo(s). La comparación en línea está disponible cuando hay conexión a Internet.',
    'Verificação local concluída: Kacou $chapter contém $paragraphCount parágrafo(s). A comparação online está disponível quando há conexão com a Internet.',
  );
  String created(String path) => _text(
    'Document créé : $path',
    'Document created: $path',
    'Documento creado: $path',
    'Documento criado: $path',
  );
  String get shared => _text(
    'Document prêt pour le partage.',
    'Document ready to share.',
    'Documento listo para compartir.',
    'Documento pronto para compartilhar.',
  );
  String shareStarted(Object value) => _text(
    'Partage lancé avec $value.',
    'Sharing started with $value.',
    'Compartición iniciada con $value.',
    'Compartilhamento iniciado com $value.',
  );
  String shareNotFinished(Object error) => _text(
    'Partage non terminé : ${technicalError(error)}',
    'Sharing did not finish: ${technicalError(error)}',
    'La compartición no terminó: ${technicalError(error)}',
    'O compartilhamento não terminou: ${technicalError(error)}',
  );
  String get wordPageOpenFailed => _text(
    'Impossible d’ouvrir la page du complément Word.',
    'Unable to open the Word add-in page.',
    'No se pudo abrir la página del complemento de Word.',
    'Não foi possível abrir a página do suplemento do Word.',
  );
  String get officeSelectionReceived => _text(
    'Texte chargé depuis Word. Complète les informations du chapitre, puis génère le DOCX pour le réinsérer à la sélection.',
    'Text loaded from Word. Complete the chapter details, then generate the DOCX to replace the selection.',
    'Texto cargado desde Word. Completa los datos del capítulo y genera el DOCX para reemplazar la selección.',
    'Texto carregado do Word. Complete os dados do capítulo e gere o DOCX para substituir a seleção.',
  );
  String get officeDocumentInserted => _text(
    'Le document formaté a été inséré dans Word à la place de la sélection.',
    'The formatted document was inserted in Word in place of the selection.',
    'El documento con formato se insertó en Word en lugar de la selección.',
    'O documento formatado foi inserido no Word no lugar da seleção.',
  );
  String get officeTransferFailed => _text(
    'Word n’a pas confirmé l’insertion. Le DOCX reste disponible en téléchargement.',
    'Word did not confirm insertion. The DOCX is still available to download.',
    'Word no confirmó la inserción. El DOCX sigue disponible para descargar.',
    'O Word não confirmou a inserção. O DOCX continua disponível para baixar.',
  );
  String get browserPageOpenFailed => _text(
    'Impossible d’ouvrir la page de l’extension navigateur.',
    'Unable to open the browser extension page.',
    'No se pudo abrir la página de la extensión del navegador.',
    'Não foi possível abrir a página da extensão do navegador.',
  );
  String get shareCancelled => _text(
    'Partage annulé. Le document reste dans votre bibliothèque.',
    'Sharing cancelled. The document remains in your library.',
    'Compartición cancelada. El documento permanece en tu biblioteca.',
    'Compartilhamento cancelado. O documento continua na sua biblioteca.',
  );
  String get browserShareFallback => _text(
    'Le navigateur a ouvert le partage ou téléchargé une copie selon ses capacités.',
    'The browser opened sharing or downloaded a copy according to its capabilities.',
    'El navegador abrió la compartición o descargó una copia según sus capacidades.',
    'O navegador abriu o compartilhamento ou baixou uma cópia conforme seus recursos.',
  );
  String get systemShareFallback => _text(
    'Le système ne confirme pas l’application destinataire. Le document reste enregistré.',
    'The system did not confirm the target app. The document remains saved.',
    'El sistema no confirmó la aplicación de destino. El documento sigue guardado.',
    'O sistema não confirmou o aplicativo de destino. O documento continua salvo.',
  );
  String get generatedDownloadHint => _text(
    'Document généré. Utilisez Télécharger ou Partager pour conserver une copie.',
    'Document generated. Use Download or Share to keep a copy.',
    'Documento generado. Usa Descargar o Compartir para conservar una copia.',
    'Documento gerado. Use Baixar ou Compartilhar para guardar uma cópia.',
  );
  String get shareDownloadRequired => _text(
    'Générez un Word pour activer le partage et le téléchargement.',
    'Generate a Word file to enable sharing and downloading.',
    'Genera un Word para activar la compartición y la descarga.',
    'Gere um Word para ativar o compartilhamento e o download.',
  );
  String get saveDialogTitle => _text(
    'Enregistrer dans mes fichiers ou mon cloud',
    'Save to my files or cloud',
    'Guardar en mis archivos o en mi nube',
    'Salvar nos meus arquivos ou na minha nuvem',
  );
  String get browserFileShareUnavailable => _text(
    'Le partage de fichiers n’est pas disponible dans ce navigateur. Utilisez « Enregistrer une copie », puis partagez le Word depuis vos fichiers.',
    'File sharing is not available in this browser. Use “Save a copy”, then share the Word file from your files.',
    'La compartición de archivos no está disponible en este navegador. Usa «Guardar una copia» y comparte el Word desde tus archivos.',
    'O compartilhamento de arquivos não está disponível neste navegador. Use “Salvar uma cópia” e compartilhe o Word pelos seus arquivos.',
  );
  String get generatedWordRequired => _text(
    'Générez un Word pour activer la sauvegarde.',
    'Generate a Word file to enable backup.',
    'Genera un Word para activar la copia de seguridad.',
    'Gere um Word para ativar o backup.',
  );
  String get previewTitle => _text(
    'Aperçu de la page',
    'Page preview',
    'Vista previa de la página',
    'Pré-visualização da página',
  );
  String get previewShort =>
      _text('Aperçu', 'Preview', 'Vista previa', 'Prévia');
  String get previewEmpty => _text(
    'L’aperçu du Word apparaîtra ici dès que vous saisirez le titre ou le texte.',
    'The Word preview appears here as soon as you type the title or text.',
    'La vista previa de Word aparecerá aquí en cuanto escribas el título o el texto.',
    'A prévia do Word aparecerá aqui assim que você digitar o título ou o texto.',
  );
  String previewPage(int page, int count) => _text(
    'Page $page sur $count',
    'Page $page of $count',
    'Página $page de $count',
    'Página $page de $count',
  );
  String get close => _text('Fermer', 'Close', 'Cerrar', 'Fechar');
  String get changeStyle => _text(
    'Changer de style',
    'Change style',
    'Cambiar estilo',
    'Alterar estilo',
  );
  String designLabel(DesignMode mode) => switch (mode) {
    DesignMode.edition => _text('Papier', 'Paper', 'Papel', 'Papel'),
    DesignMode.nocturne => _text('Cabine', 'Booth', 'Cabina', 'Cabine'),
    DesignMode.system => _text('Système', 'System', 'Sistema', 'Sistema'),
    DesignMode.aura => 'Aura',
  };
  String designDescription(DesignMode mode) => switch (mode) {
    DesignMode.edition => _text(
      'Clair et sobre',
      'Light and plain',
      'Claro y sobrio',
      'Claro e sóbrio',
    ),
    DesignMode.nocturne => _text(
      'Sombre et reposant',
      'Dark and restful',
      'Oscuro y descansado',
      'Escuro e repousante',
    ),
    DesignMode.system => _text(
      'Suit l’appareil',
      'Follows the device',
      'Sigue el dispositivo',
      'Segue o dispositivo',
    ),
    DesignMode.aura => _text(
      'Violet lumineux',
      'Luminous violet',
      'Violeta luminoso',
      'Violeta luminoso',
    ),
  };
  String error(Object error) => _text(
    'Erreur : ${technicalError(error)}',
    'Error: ${technicalError(error)}',
    'Error: ${technicalError(error)}',
    'Erro: ${technicalError(error)}',
  );
  String words(int count) => _text(
    '$count mots',
    '$count words',
    '$count palabras',
    '$count palavras',
  );

  String _text(String fr, String en, String es, String pt) {
    return switch (language) {
      AppLanguage.fr => fr,
      AppLanguage.en => en,
      AppLanguage.es => es,
      AppLanguage.pt => pt,
    };
  }
}

class DocxGeneratorApp extends StatefulWidget {
  const DocxGeneratorApp({super.key, this.skipStorageSetup = false});

  final bool skipStorageSetup;

  @override
  State<DocxGeneratorApp> createState() => _DocxGeneratorAppState();
}

class _DocxGeneratorAppState extends State<DocxGeneratorApp>
    with WidgetsBindingObserver {
  late AppLanguage _language;
  DesignMode _designMode = DesignMode.edition;
  late Brightness _platformBrightness;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    _platformBrightness = dispatcher.platformBrightness;
    final systemLanguage = dispatcher.locale.languageCode;
    _language = AppLanguage.values.firstWhere(
      (language) => language.name == systemLanguage,
      orElse: () => AppLanguage.en,
    );
    if (!widget.skipStorageSetup) {
      unawaited(
        readPreference('style').then((saved) {
          final mode = DesignMode.fromName(saved);
          if (mounted && mode != null) setState(() => _designMode = mode);
        }),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (brightness != _platformBrightness) {
      setState(() => _platformBrightness = brightness);
    }
  }

  void _setDesignMode(DesignMode mode) {
    setState(() => _designMode = mode);
    if (!widget.skipStorageSetup) {
      unawaited(writePreference('style', mode.name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    final palette = DesignPalette.forMode(
      _designMode,
      platformDesign: platformDesign,
      platformBrightness: _platformBrightness,
    );
    final brightness = palette.isDark ? Brightness.dark : Brightness.light;
    final flat = _designMode.resolve(_platformBrightness) != DesignMode.aura;
    return MaterialApp(
      title: _appName,
      locale: Locale(_language.name),
      supportedLocales: const [
        Locale('fr'),
        Locale('en'),
        Locale('es'),
        Locale('pt'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      themeMode: palette.isDark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => SurfaceStyle(
        flat: flat,
        edge: palette.line,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: _appTheme(platformDesign, palette, brightness),
      darkTheme: _appTheme(platformDesign, palette, brightness),
      home: widget.skipStorageSetup
          ? GeneratorPage(
              draftsEnabled: false,
              initialLanguage: _language,
              onLanguageChanged: (language) =>
                  setState(() => _language = language),
              designMode: _designMode,
              onDesignModeChanged: _setDesignMode,
            )
          : StorageGate(
              locale: _language.name,
              child: GeneratorPage(
                initialLanguage: _language,
                onLanguageChanged: (language) =>
                    setState(() => _language = language),
                designMode: _designMode,
                onDesignModeChanged: _setDesignMode,
              ),
            ),
    );
  }

  ThemeData _appTheme(
    PlatformDesign platformDesign,
    DesignPalette palette,
    Brightness brightness,
  ) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: brightness,
        ).copyWith(
          primary: palette.accent,
          onPrimary: palette.accentText,
          surface: palette.surfaceStrong,
          onSurface: palette.text,
          onSurfaceVariant: palette.mutedText,
          outline: palette.border,
          outlineVariant: palette.line,
          error: palette.bad,
        );
    return ThemeData(
      platform: platformDesign.platform,
      brightness: brightness,
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.surfaceStrong,
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surfaceStrong,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.line),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surfaceStrong,
        surfaceTintColor: Colors.transparent,
      ),
      fontFamily: platformDesign.fontFamily,
      fontFamilyFallback: const ['Inter', 'Arial', 'sans-serif'],
      typography: Typography.material2021(platform: platformDesign.platform),
      visualDensity: platformDesign.isDesktop
          ? VisualDensity.compact
          : VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.background,
        foregroundColor: palette.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: palette.surfaceStrong,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.line),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.input,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(platformDesign.controlRadius),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(platformDesign.controlRadius),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(platformDesign.controlRadius),
          borderSide: BorderSide(color: palette.accent, width: 2),
        ),
        helperStyle: TextStyle(color: palette.mutedText, height: 1.35),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.accent,
          foregroundColor: palette.accentText,
          minimumSize: Size(0, platformDesign.isDesktop ? 42 : 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(platformDesign.buttonRadius),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.text,
          minimumSize: Size(0, platformDesign.isDesktop ? 42 : 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(platformDesign.buttonRadius),
          ),
          side: BorderSide(color: palette.border),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: palette.accent),
      ),
    );
  }
}

class _ReferenceCheckResult {
  const _ReferenceCheckResult({required this.errors, required this.message});

  factory _ReferenceCheckResult.ok(String? message) {
    return _ReferenceCheckResult(errors: const [], message: message);
  }

  factory _ReferenceCheckResult.error(String error) {
    return _ReferenceCheckResult(errors: [error], message: null);
  }

  factory _ReferenceCheckResult.errors(List<String> errors) {
    return _ReferenceCheckResult(errors: errors, message: null);
  }

  final List<String> errors;
  final String? message;
}

class GeneratorPage extends StatefulWidget {
  const GeneratorPage({
    super.key,
    this.draftsEnabled = true,
    this.draftRepository,
    this.initialLanguage,
    this.onLanguageChanged,
    this.designMode,
    this.onDesignModeChanged,
  });
  final bool draftsEnabled;
  final DraftRepository? draftRepository;
  final AppLanguage? initialLanguage;
  final ValueChanged<AppLanguage>? onLanguageChanged;
  final DesignMode? designMode;
  final ValueChanged<DesignMode>? onDesignModeChanged;

  @override
  State<GeneratorPage> createState() => _GeneratorPageState();
}

class _GeneratorPageState extends State<GeneratorPage>
    with SingleTickerProviderStateMixin {
  DraftSession? _drafts;
  bool _applyingDraft = false;
  final _chapterTitleController = TextEditingController();
  final _subtitleController = TextEditingController();
  final _similarChaptersController = TextEditingController();
  final _manualTextController = TextEditingController();
  final _downloadUrlController = TextEditingController();
  final _fileNameController = TextEditingController(text: 'document_genere');
  final _documentLanguageController = TextEditingController();
  final _personNameController = TextEditingController();
  final _previewTick = ValueNotifier<int>(0);
  Timer? _previewTimer;
  int? _previewKey;
  List<ParsedDocument>? _previewDocuments;
  final _titleFocus = FocusNode(debugLabel: 'titre');
  final _subtitleFocus = FocusNode(debugLabel: 'sous-titre');
  final _manualTextFocus = FocusNode(debugLabel: 'texte');
  final _referenceService = const SermonReferenceService();
  final _aiAssistant = const LocalAiAssistant();
  final _officeBridge = OfficeBridge();
  final List<DocumentSource> _fileSources = [];
  final List<TextEditingController> _fileSourceControllers = [];
  AppLanguage _language = AppLanguage.fr;
  DesignMode _localDesignMode = DesignMode.edition;
  DesignMode get _designMode => widget.designMode ?? _localDesignMode;
  bool get _auraMode =>
      _designMode.resolve(MediaQuery.platformBrightnessOf(context)) ==
      DesignMode.aura;
  bool _isGenerating = false;
  bool _officeSelectionImported = false;
  bool _isDownloading = false;
  bool _isAiReviewing = false;
  String? _status;
  String? _generatedPath;
  String? _libraryPath;
  CloudDocument? _cloudDocument;
  String? _aiReview;
  List<String> _issueMessages = const [];
  String? _availableUpdateVersion;
  String? _updateDownloadUrl;
  bool _showReleaseNotice = false;
  late final AnimationController _ambientController;

  AppStrings get _strings => AppStrings(_language);
  DesignPalette get _palette => DesignPalette.forMode(
    _designMode,
    platformDesign: PlatformDesign.current(),
    platformBrightness: MediaQuery.platformBrightnessOf(context),
  );

  void _changeDesignMode(DesignMode mode) {
    if (widget.onDesignModeChanged != null) {
      widget.onDesignModeChanged!(mode);
    } else {
      setState(() => _localDesignMode = mode);
    }
  }

  /// Le fond animé n'existe qu'en Aura : ailleurs, aucune animation permanente.
  void _syncAmbient() {
    final animate = _auraMode && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_ambientController.isAnimating) {
      _ambientController.repeat(reverse: true);
    } else if (!animate && _ambientController.isAnimating) {
      _ambientController.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    var draftRestore = Future<void>.value();
    _language = widget.initialLanguage ?? AppLanguage.fr;
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    _chapterTitleController.addListener(_syncAutomaticFileName);
    _documentLanguageController.addListener(_syncAutomaticFileName);
    _manualTextController.addListener(_invalidateEditedText);
    _subtitleController.addListener(_invalidateEditedText);
    _chapterTitleController.addListener(_invalidateEditedText);
    _documentLanguageController.addListener(_invalidateEditedText);
    if (widget.draftsEnabled) {
      _drafts = DraftSession(widget.draftRepository ?? DraftStore());
      _drafts!.addListener(_draftStatusChanged);
      for (final field in _draftFields.values) {
        field.addListener(_draftChanged);
      }
      draftRestore = _restoreDraft();
    }
    unawaited(draftRestore.then((_) => _importOfficeSelection()));
    _similarChaptersController.addListener(_invalidateEditedText);
    for (final field in [
      _chapterTitleController,
      _subtitleController,
      _similarChaptersController,
      _manualTextController,
      _documentLanguageController,
    ]) {
      field.addListener(_schedulePreview);
    }
    _personNameController.addListener(_invalidateEditedText);
    _fileNameController.addListener(_invalidateEditedText);
    _checkForUpdateNotice();
    _showNewReleaseOnce();
  }

  Future<void> _showNewReleaseOnce() async {
    final isNew = await markReleaseSeen(_appVersion);
    if (mounted && isNew) setState(() => _showReleaseNotice = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAmbient();
  }

  @override
  void didUpdateWidget(covariant GeneratorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.designMode != widget.designMode) _syncAmbient();
  }

  @override
  void dispose() {
    for (final field in _draftFields.values) {
      field.removeListener(_draftChanged);
    }
    _drafts?.removeListener(_draftStatusChanged);
    _drafts?.dispose();
    _ambientController.dispose();
    _chapterTitleController.removeListener(_syncAutomaticFileName);
    _documentLanguageController.removeListener(_syncAutomaticFileName);
    _subtitleController.removeListener(_invalidateEditedText);
    _chapterTitleController.removeListener(_invalidateEditedText);
    _documentLanguageController.removeListener(_invalidateEditedText);
    _chapterTitleController.dispose();
    _titleFocus.dispose();
    _previewTimer?.cancel();
    _previewTick.dispose();
    _subtitleFocus.dispose();
    _manualTextFocus.dispose();
    _subtitleController.dispose();
    _similarChaptersController.dispose();
    _manualTextController.removeListener(_invalidateEditedText);
    _manualTextController.dispose();
    _downloadUrlController.dispose();
    _fileNameController.dispose();
    _documentLanguageController.dispose();
    _personNameController.dispose();
    for (final controller in _fileSourceControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _invalidateEditedText() {
    if (!mounted) return;
    setState(() {
      _issueMessages = const [];
      _status = null;
      _aiReview = null;
      _cloudDocument = null;
      _generatedPath = null;
      _libraryPath = null;
    });
  }

  Map<String, TextEditingController> get _draftFields => {
    'title': _chapterTitleController,
    'subtitle': _subtitleController,
    'similar': _similarChaptersController,
    'text': _manualTextController,
    'url': _downloadUrlController,
    'fileName': _fileNameController,
    'language': _documentLanguageController,
    'person': _personNameController,
  };
  Map<String, dynamic> _draftSnapshot() => {
    for (final entry in _draftFields.entries) entry.key: entry.value.text,
    'uiLanguage': _language.name,
    'sources': _fileSources
        .map(
          (s) => {
            'name': s.name,
            'text': s.text,
            'isImportedDocx': s.isImportedDocx,
          },
        )
        .toList(),
  };
  void _draftStatusChanged() {
    if (mounted) setState(() {});
  }

  void _draftChanged() {
    if (!_applyingDraft) _drafts?.change(_draftSnapshot());
  }

  void _addFileSource(DocumentSource source) {
    final controller = TextEditingController(text: source.text);
    controller.addListener(() => _fileSourceChanged(controller));
    _fileSources.add(source);
    _fileSourceControllers.add(controller);
  }

  void _fileSourceChanged(TextEditingController controller) {
    final index = _fileSourceControllers.indexOf(controller);
    if (index < 0 || _applyingDraft) return;
    final source = _fileSources[index];
    if (source.text == controller.text) return;
    _fileSources[index] = DocumentSource(
      name: source.name,
      text: controller.text,
      isImportedDocx: source.isImportedDocx,
    );
    _invalidateEditedText();
    _draftChanged();
  }

  void _clearFileSources() {
    for (final controller in _fileSourceControllers) {
      controller.dispose();
    }
    _fileSourceControllers.clear();
    _fileSources.clear();
  }

  void _replaceFileSources(Iterable<DocumentSource> sources) {
    _clearFileSources();
    for (final source in sources) {
      _addFileSource(source);
    }
  }

  void _applyDraft(Map<String, dynamic> data) {
    _applyingDraft = true;
    try {
      final savedLanguage = data['uiLanguage'] as String?;
      if (savedLanguage != null) {
        _language = AppLanguage.values.firstWhere(
          (language) => language.name == savedLanguage,
          orElse: () => _language,
        );
        widget.onLanguageChanged?.call(_language);
      }
      // Restore fields in order, including the saved file name after the
      // automatic name listeners have run.
      for (final entry in _draftFields.entries) {
        entry.value.text = data[entry.key] as String? ?? '';
      }
      _fileNameController.text =
          data['fileName'] as String? ?? 'document_genere';
      _replaceFileSources(
        (data['sources'] as List? ?? []).map(
          (s) => DocumentSource(
            name: s['name'] as String,
            text: s['text'] as String,
            isImportedDocx: s['isImportedDocx'] == true,
          ),
        ),
      );
      _invalidateEditedText();
    } finally {
      _applyingDraft = false;
    }
  }

  Future<void> _restoreDraft() async {
    final data = await _drafts!.load();
    if (mounted && data != null) _applyDraft(data);
  }

  Future<void> _importOfficeSelection() async {
    if (!_officeBridge.active) return;
    try {
      final text = await _officeBridge.receiveSelection();
      if (!mounted || text.trim().isEmpty) return;
      _officeSelectionImported = true;
      _manualTextController.text = text;
      _setStatus(_strings.officeSelectionReceived);
    } catch (error) {
      if (mounted) _setStatus(_strings.error(error));
    }
  }

  String _draftLabel(String fr, String en, String es, String pt) =>
      _strings._text(fr, en, es, pt);
  Widget _draftPanel() {
    final session = _drafts!;
    final text = session.error != null
        ? _draftLabel(
            'Enregistrement non confirmé. Votre texte reste à l’écran ; réessayez.',
            'Save not confirmed. Your text is still on screen; retry.',
            'Guardado sin confirmar. El texto sigue en pantalla; reintente.',
            'Salvamento não confirmado. O texto permanece na tela; tente novamente.',
          )
        : session.saving || session.dirty
        ? _draftLabel(
            'Enregistrement du brouillon…',
            'Saving draft…',
            'Guardando borrador…',
            'Salvando rascunho…',
          )
        : session.savedAt != null
        ? _draftLabel(
            'Brouillon enregistré sur cet appareil',
            'Draft saved on this device',
            'Borrador guardado en este dispositivo',
            'Rascunho salvo neste dispositivo',
          )
        : _draftLabel(
            'Sauvegarde automatique du brouillon prête',
            'Draft autosave ready',
            'Guardado automático listo',
            'Salvamento automático pronto',
          );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _palette.surfaceStrong,
        borderRadius: BorderRadius.circular(
          PlatformDesign.current().nestedRadius,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            key: const ValueKey('draft-status'),
            children: [
              AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                child: Icon(
                  session.error != null
                      ? Icons.error_outline_rounded
                      : session.saving || session.dirty
                      ? Icons.sync_rounded
                      : session.savedAt != null
                      ? Icons.check_circle_outline_rounded
                      : Icons.edit_note_rounded,
                  key: ValueKey(
                    '${session.error != null}-${session.saving || session.dirty}-${session.savedAt != null}',
                  ),
                  color: session.error != null
                      ? _palette.accentText
                      : _palette.accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  child: Text(
                    text,
                    key: ValueKey(text),
                    style: TextStyle(
                      color: session.error != null
                          ? _palette.accentText
                          : _palette.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (session.savedAt != null)
            Text(
              session.savedAt!.toLocal().toString().split('.').first,
              style: TextStyle(color: _palette.mutedText, fontSize: 12),
            ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: session.saving
                    ? null
                    : () async {
                        try {
                          await session.flush();
                        } catch (_) {}
                      },
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  _draftLabel('Enregistrer', 'Save', 'Guardar', 'Salvar'),
                ),
              ),
              TextButton.icon(
                onPressed: session.saving ? null : _showDraftHistory,
                icon: const Icon(Icons.history),
                label: Text(
                  _draftLabel(
                    'Historique local',
                    'Local history',
                    'Historial local',
                    'Histórico local',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showDraftHistory() async {
    final session = _drafts!;
    try {
      final versions = await session.repository.history();
      if (!mounted) return;
      final id = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            _draftLabel(
              'Historique local · 50 dernières versions',
              'Local history · latest 50 versions',
              'Historial local · últimas 50 versiones',
              'Histórico local · últimas 50 versões',
            ),
          ),
          content: SizedBox(
            width: 560,
            height: 360,
            child: versions.isEmpty
                ? Text(
                    _draftLabel(
                      'Aucune version enregistrée.',
                      'No saved versions.',
                      'No hay versiones guardadas.',
                      'Nenhuma versão salva.',
                    ),
                  )
                : ListView.builder(
                    itemCount: versions.length,
                    itemBuilder: (context, i) {
                      final v = versions[i];
                      return ListTile(
                        title: Text(
                          (v['title'] as String).isEmpty
                              ? _draftLabel(
                                  'Sans titre',
                                  'Untitled',
                                  'Sin título',
                                  'Sem título',
                                )
                              : v['title'] as String,
                        ),
                        subtitle: Text(
                          DateTime.parse(
                            v['savedAt'] as String,
                          ).toLocal().toString().split('.').first,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(context, v['id'] as String),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_draftLabel('Fermer', 'Close', 'Cerrar', 'Fechar')),
            ),
          ],
        ),
      );
      if (id == null || !mounted) return;
      final revision = await session.repository.read(id);
      final data = Map<String, dynamic>.from(revision['data'] as Map);
      if (!mounted) return;
      final restore = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            _draftLabel(
              'Restaurer cette version ?',
              'Restore this version?',
              '¿Restaurar esta versión?',
              'Restaurar esta versão?',
            ),
          ),
          content: SizedBox(
            width: 560,
            height: 300,
            child: SingleChildScrollView(
              child: SelectableText(
                '${data['title']}\n${data['subtitle']}\n\n${data['text']}\n\n${(data['sources'] as List? ?? []).map((s) => '${s['name']}\n${s['text']}').join('\n\n')}',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                _draftLabel('Annuler', 'Cancel', 'Cancelar', 'Cancelar'),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                _draftLabel('Restaurer', 'Restore', 'Restaurar', 'Restaurar'),
              ),
            ),
          ],
        ),
      );
      if (restore != true || !mounted) return;
      // Preserve the current draft before replacing it. Restoration itself is
      // a new revision, so both versions remain recoverable.
      await session.flush();
      if (!mounted) return;
      _applyDraft(data);
      _draftChanged();
      await session.flush();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _draftLabel(
                    'Historique indisponible : ',
                    'History unavailable: ',
                    'Historial no disponible: ',
                    'Histórico indisponível: ',
                  ) +
                  e.toString(),
            ),
          ),
        );
      }
    }
  }

  void _syncAutomaticFileName() {
    final chapterNumber = DocxBuilder.extractKacouChapterNumber(
      _chapterTitleController.text,
    );
    final language = _documentLanguageController.text.trim();
    if (chapterNumber == null || language.isEmpty) {
      return;
    }

    final nextName = _automaticFileName(
      chapterNumber: chapterNumber,
      language: language,
    );
    if (_fileNameController.text != nextName) {
      _fileNameController.text = nextName;
    }
  }

  void _setStatus(String? value, {List<String>? issues}) {
    if (!mounted) return;
    setState(() {
      _status = value;
      _issueMessages =
          issues ??
          (value != null &&
                  RegExp(
                    r'(erreur|error|erro|manquant|missing|incorrect|impossible)',
                    caseSensitive: false,
                  ).hasMatch(value)
              ? _extractIssueMessages(value)
              : const []);
    });
  }

  List<String> _extractIssueMessages(String? value) {
    if (value == null || value.trim().isEmpty) return const [];
    final lines = value
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.length <= 1) return lines;
    return lines.skip(1).toList(growable: false);
  }

  Future<void> _reviewWithAi() async {
    if (_manualTextController.text.trim().isEmpty && _fileSources.isEmpty) {
      _setStatus(_strings.assistantSetup);
      return;
    }
    setState(() {
      _isAiReviewing = true;
      _aiReview = null;
    });
    try {
      final text = [
        if (_manualTextController.text.trim().isNotEmpty)
          _manualTextController.text,
        ..._fileSources.map((source) => source.text),
      ].join('\n\n');
      final review = await _aiAssistant.reviewChapter(
        title: _chapterTitleController.text,
        language: _documentLanguageController.text,
        text: text,
        uiLocale: _language.name,
      );
      if (mounted) setState(() => _aiReview = review);
    } catch (error) {
      _setStatus(
        '${_strings.assistantSetup}\n${_strings.technicalError(error)}',
      );
    } finally {
      if (mounted) setState(() => _isAiReviewing = false);
    }
  }

  Future<void> _checkForUpdateNotice() async {
    if (_updateManifestUrl.isEmpty) {
      return;
    }

    final uri = Uri.tryParse(_updateManifestUrl);
    if (uri == null || !uri.hasScheme) {
      return;
    }

    try {
      final response = await http
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return;
      }

      final payload = jsonDecode(response.body);
      if (payload is! Map<String, dynamic>) {
        return;
      }

      final latestVersion = payload['version']?.toString().trim() ?? '';
      final fallbackUrl = payload['downloadUrl']?.toString().trim() ?? '';
      final downloadUrl = kIsWeb
          ? payload['webUrl']?.toString().trim() ?? fallbackUrl
          : Platform.isMacOS
          ? payload['macDownloadUrl']?.toString().trim() ?? fallbackUrl
          : Platform.isWindows
          ? payload['windowsDownloadUrl']?.toString().trim() ?? fallbackUrl
          : Platform.isLinux
          ? payload['linuxDownloadUrl']?.toString().trim() ?? fallbackUrl
          : fallbackUrl;

      if (latestVersion.isEmpty ||
          !_isVersionNewer(latestVersion, _appVersion) ||
          !mounted) {
        return;
      }

      setState(() {
        _updateDownloadUrl = downloadUrl;
        _availableUpdateVersion = latestVersion;
      });
    } catch (_) {
      // Update checks are advisory. Offline users can keep working.
    }
  }

  Future<void> _openUpdateDownload() async {
    final uri = Uri.tryParse(_updateDownloadUrl ?? '');
    if (uri == null ||
        !uri.hasScheme ||
        !await launchUrl(
          uri,
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
        )) {
      if (mounted) {
        _setStatus(_strings.updateDownloadFailed);
      }
    }
  }

  Future<void> _openGeneratedDocument() async {
    final path = _generatedPath ?? _libraryPath;
    if (path == null || kIsWeb) return;
    final opened = await launchUrl(
      Uri.file(path),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      _setStatus(
        _strings.openDocumentFailed,
        issues: [_strings.openDocumentFailed],
      );
    }
  }

  Future<String?> _saveInLibrary(String fileName, Uint8List bytes) async {
    final document = CloudDocument(
      bytes,
      fileName,
      _documentLanguageController.text,
      _personNameController.text,
    );
    final storage = CloudStorage();
    await storage.restore();
    try {
      final path = await storage.save(document);
      return storage.mode == 'folder'
          ? _strings.synchronizedCopy(storage.provider ?? '', path)
          : _strings.libraryLocation(path);
    } catch (error) {
      if (error.toString().contains('Version locale conservée')) {
        return _strings.folderCopyUnconfirmed;
      }
      rethrow;
    }
  }

  Future<void> _shareDocumentPath() async {
    final path = _libraryPath ?? _generatedPath;
    if (path == null || kIsWeb) return;
    final result = await SharePlus.instance.share(
      ShareParams(
        title: _strings.appTitle,
        sharePositionOrigin: _shareOrigin(),
        files: [XFile(path, mimeType: _docxMimeType)],
      ),
    );
    _setShareResult(result);
  }

  void _setShareResult(ShareResult result) {
    switch (result.status) {
      case ShareResultStatus.success:
        _setStatus(_strings.shareStarted(result.raw));
        return;
      case ShareResultStatus.dismissed:
        _setStatus(_strings.shareCancelled);
        return;
      case ShareResultStatus.unavailable:
        _setStatus(
          kIsWeb ? _strings.browserShareFallback : _strings.systemShareFallback,
        );
        return;
    }
  }

  Rect? _shareOrigin() {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  Future<void> _shareLatestDocument() async {
    final document = _cloudDocument;
    if (document == null) return;
    try {
      final ShareResult result;
      if (kIsWeb) {
        result = await SharePlus.instance.share(
          ShareParams(
            title: document.name,
            downloadFallbackEnabled: false,
            sharePositionOrigin: _shareOrigin(),
            files: [
              XFile.fromData(
                document.bytes,
                mimeType: _docxMimeType,
                name: document.name,
              ),
            ],
          ),
        );
      } else if (_libraryPath != null || _generatedPath != null) {
        final path = _libraryPath ?? _generatedPath!;
        result = await _shareDocumentPathOverride(path);
      } else {
        result = await _shareGeneratedFile(document.name, document.bytes);
      }
      _setShareResult(result);
    } catch (error) {
      _setStatus(_strings.shareNotFinished(error));
    }
  }

  Future<void> _downloadLatestForWord() async {
    final document = _cloudDocument;
    if (document == null) return;
    if (!kIsWeb && (_generatedPath != null || _libraryPath != null)) {
      await _openGeneratedDocument();
      return;
    }
    await _exportCloudCopy(document.name, document.bytes);
  }

  Future<void> _openWordAddIn() async {
    final opened = await launchUrl(
      Uri.parse('https://nikaisedoua-source.github.io/dec-docx/word.html'),
      mode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
    );
    if (!opened) _setStatus(_strings.wordPageOpenFailed);
  }

  Future<void> _openBrowserExtension() async {
    final opened = await launchUrl(
      Uri.parse(
        'https://nikaisedoua-source.github.io/dec-docx/navigateurs.html',
      ),
      mode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
    );
    if (!opened) {
      _setStatus(_strings.browserPageOpenFailed);
    }
  }

  /// Texte de la prédication (titre en tête), comme pour la brochure.
  String _sermonTextWithTitle() {
    final title = _chapterTitleController.text.trim();
    final text = [
      if (_manualTextController.text.trim().isNotEmpty)
        _manualTextController.text.trim(),
      ..._fileSources.map((source) => source.text.trim()),
    ].join('\n');
    final startsWithTitle =
        title.isEmpty ||
        text.toLowerCase().startsWith(title.toLowerCase().split(':').first);
    return text.isEmpty || startsWithTitle ? text : '$title\n$text';
  }

  /// Mini-Studio (téléprompteur d'enregistrement) avec le texte en cours :
  /// le texte voyage compressé dans le fragment (#), jamais envoyé au serveur.
  Future<void> _openStudio() async {
    const studio = 'https://pdfstudio-ten.vercel.app/studio/';
    final text = _sermonTextWithTitle();
    var url = studio;
    if (text.trim().isNotEmpty) {
      final packed = base64Url
          .encode(Deflate(utf8.encode(text)).getBytes())
          .replaceAll('=', '');
      url = '$studio#from=DEC%20DOCX&text=$packed';
    }
    final opened = await launchUrl(
      Uri.parse(url),
      mode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
      webOnlyWindowName: kIsWeb ? 'ministudio' : null,
    );
    if (!opened) _setStatus('Impossible d’ouvrir Mini-Studio.');
  }

  void _openBrochure() {
    final palette = _palette;
    final text = _sermonTextWithTitle();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BrochurePage(
          colors: BrochureColors(
            background: palette.background,
            surface: palette.surfaceStrong,
            text: palette.text,
            mutedText: palette.mutedText,
            accent: palette.accent,
            accentText: palette.accentText,
            border: palette.border,
          ),
          initialSermonText: text,
        ),
      ),
    );
  }

  Future<void> _openPdfStudio() async {
    final opened = await launchUrl(
      Uri.parse('https://pdfstudio-ten.vercel.app/'),
      mode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
    );
    if (!opened) _setStatus('Impossible d’ouvrir PDF Studio.');
  }

  Future<void> _openLibraryFolder() async {
    final path = _libraryPath;
    if (path == null || kIsWeb) return;
    final opened = await launchUrl(
      Uri.file(File(path).parent.path),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      _setStatus(_strings.openDocumentFailed);
    }
  }

  Future<void> _pickFiles() async {
    final result = await FilePicker.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md', 'docx', 'pdf'],
      withData: true,
    );

    if (result == null) {
      return;
    }

    final imported = <DocumentSource>[];
    var pdfError = false;
    for (final file in result.files) {
      final bytes = await _readPlatformFile(file);
      if (bytes == null) {
        continue;
      }

      final extension = file.extension?.toLowerCase();
      late final String rawText;
      try {
        rawText = extension == 'pdf'
            ? await _extractPdfText(bytes)
            : extension == 'docx'
            ? DocxBuilder.extractTextFromDocx(bytes)
            : utf8.decode(bytes, allowMalformed: true);
      } catch (_) {
        if (extension == 'pdf') {
          pdfError = true;
        }
        continue;
      }
      if (rawText.trim().isEmpty) {
        if (extension == 'pdf') {
          pdfError = true;
        }
        continue;
      }
      final text = _normalizeWebText(rawText);

      imported.add(
        DocumentSource(
          name: _fileTitle(file.name),
          text: text,
          isImportedDocx: extension == 'docx',
        ),
      );
    }

    _invalidateEditedText();
    setState(() {
      for (final source in imported) {
        _addFileSource(source);
      }
      _status = imported.isEmpty
          ? (pdfError ? _strings.pdfReadFailed : _strings.unreadableFile)
          : _strings.filesAdded(imported.length);
      _issueMessages = const [];
    });
    _draftChanged();
  }

  Future<String> _extractPdfText(Uint8List bytes) async {
    if (kIsWeb) return extractWebPdfText(bytes);
    final document = PdfDocument(inputBytes: bytes);
    try {
      return PdfTextExtractor(document).extractText();
    } finally {
      document.dispose();
    }
  }

  Future<void> _downloadTextFromUrl() async {
    final uri = Uri.tryParse(_downloadUrlController.text.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      _setStatus(_strings.invalidUrl);
      return;
    }

    setState(() {
      _isDownloading = true;
      _status = null;
      _generatedPath = null;
      _issueMessages = const [];
    });

    final client = HttpClient();
    try {
      final request = await client.getUrl(uri);
      final response = await request.close();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }

      final bytes = await consolidateHttpClientResponseBytes(response);
      final rawText = utf8.decode(bytes, allowMalformed: true);
      final text = _normalizeWebText(rawText);
      final title = _fileTitle(
        uri.pathSegments.isEmpty
            ? uri.host
            : uri.pathSegments.last.isEmpty
            ? uri.host
            : uri.pathSegments.last,
      );

      setState(() {
        _addFileSource(DocumentSource(name: title, text: text));
        _downloadUrlController.clear();
        _status = _strings.downloaded(uri);
        _issueMessages = const [];
      });
    } catch (error) {
      _setStatus(_strings.downloadFailed(error));
    } finally {
      client.close(force: true);
      if (mounted) {
        setState(() => _isDownloading = false);
      }
    }
  }

  Future<Uint8List?> _readPlatformFile(PlatformFile file) async {
    if (file.bytes != null) {
      return file.bytes;
    }
    if (file.path != null) {
      return File(file.path!).readAsBytes();
    }
    return null;
  }

  Future<void> _generate() async {
    final input = _chapterInput();
    final documentLanguage = input.language.trim();

    setState(() {
      _isGenerating = true;
      _status = _strings.comparingReference;
      _issueMessages = const [];
      _generatedPath = null;
      _libraryPath = null;
    });

    try {
      if (documentLanguage.isEmpty) {
        _setStatus(
          _strings.languageRequired,
          issues: [_strings.languageRequired],
        );
        return;
      }

      final validation = DocxBuilder.validateChapter(input);
      if (validation.hasErrors) {
        _setStatus(
          _strings.validationErrors(validation.errors),
          issues: validation.errors,
        );
        return;
      }

      final document = validation.documents.first;
      final referenceCheck = await _compareWithFrenchReference(input, document);
      final chapterNumber = DocxBuilder.extractKacouChapterNumber(input.title);
      final localCount = DocxBuilder.paragraphCount(document);
      var checkMessage = referenceCheck.message;
      if (referenceCheck.errors.isNotEmpty) {
        final referenceUnavailable =
            referenceCheck.errors.length == 1 &&
            referenceCheck.errors.single.startsWith('[FR-UNAVAILABLE]');
        if (!referenceUnavailable || chapterNumber == null) {
          _setStatus(
            _strings.validationErrors(referenceCheck.errors),
            issues: referenceCheck.errors,
          );
          return;
        }
        final continueLocally = await _confirmLocalOnlyGeneration(
          chapter: chapterNumber,
          paragraphCount: localCount,
        );
        if (!continueLocally) {
          _setStatus(
            _strings.validationErrors(referenceCheck.errors),
            issues: referenceCheck.errors,
          );
          return;
        }
        checkMessage = _strings.localOnlyGenerationNotice(
          chapterNumber,
          localCount,
        );
      }

      checkMessage ??= _strings.localChecksOk(
        chapter: chapterNumber!,
        paragraphCount: localCount,
      );
      final bytes = DocxBuilder.buildChapter(input);
      final fileName = _automaticFileName(
        chapterNumber: chapterNumber!,
        language: documentLanguage,
      );
      _fileNameController.text = fileName;
      setState(
        () => _cloudDocument = CloudDocument(
          bytes,
          fileName,
          documentLanguage,
          _personNameController.text,
        ),
      );

      String? libraryPath;
      try {
        libraryPath = await _saveInLibrary(fileName, bytes);
      } catch (_) {
        // The user-selected save location remains the source of truth if the
        // app library is unavailable on a restricted device.
      }
      _libraryPath = libraryPath;

      String? officeTransferWarning;
      if (_officeBridge.active) {
        var result = 'unavailable';
        try {
          result = await _officeBridge.sendDocument(bytes, fileName);
        } catch (_) {
          // Keep the generated file available if Word closes the dialog.
        }
        if (result == 'inserted') {
          _setStatus('$checkMessage\n${_strings.officeDocumentInserted}');
          return;
        }
        officeTransferWarning = _strings.officeTransferFailed;
      }

      final path = await FilePicker.saveFile(
        dialogTitle: _strings.generate,
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['docx'],
        bytes: bytes,
      );

      if (path == null) {
        final savedMessage = libraryPath == null
            ? _strings.generatedDownloadHint
            : _strings.savedInLibrary(libraryPath);
        final transferNotice = officeTransferWarning == null
            ? ''
            : '$officeTransferWarning\n';
        _setStatus('$checkMessage\n$transferNotice$savedMessage');
      } else {
        _generatedPath = path;
        final savedMessage = libraryPath == null
            ? _strings.created(path)
            : '${_strings.created(path)}\n${_strings.savedInLibrary(libraryPath)}';
        final transferNotice = officeTransferWarning == null
            ? ''
            : '$officeTransferWarning\n';
        _setStatus('$checkMessage\n$transferNotice$savedMessage');
      }
    } catch (error) {
      _setStatus(_strings.error(error));
    } finally {
      if (mounted) {
        setState(() => _isGenerating = false);
      }
    }
  }

  Future<bool> _confirmLocalOnlyGeneration({
    required int chapter,
    required int paragraphCount,
  }) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(_strings.referenceUnavailableTitle),
            content: Text(
              _strings.localOnlyConfirmation(chapter, paragraphCount),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(_strings.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(_strings.generateWithoutComparison),
              ),
            ],
          ),
        ) ??
        false;
  }

  /// Recalcule l'aperçu peu après la frappe (pas à chaque touche).
  void _schedulePreview() {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 280), () {
      if (mounted) _previewTick.value++;
    });
  }

  /// Documents tels que le Word les contiendra (mémorisés tant que rien ne change).
  List<ParsedDocument>? _currentPreview() {
    final input = _chapterInput();
    final key = Object.hash(
      input.title,
      input.subtitle,
      input.similarChapters,
      input.language,
      Object.hashAll(input.sources.map((source) => source.text)),
    );
    if (key == _previewKey) return _previewDocuments;
    _previewKey = key;
    if (input.title.trim().isEmpty && input.sources.isEmpty) {
      return _previewDocuments = null;
    }
    try {
      final documents = DocxBuilder.validateChapter(input).documents;
      return _previewDocuments = documents.isEmpty ? null : documents;
    } catch (_) {
      return _previewDocuments = null;
    }
  }

  Widget _preview({ScrollController? controller, EdgeInsets? padding}) {
    final palette = _palette;
    return ValueListenableBuilder<int>(
      valueListenable: _previewTick,
      builder: (context, _, _) => DocumentPreview(
        documents: _currentPreview(),
        pageLabel: _strings.previewPage,
        emptyLabel: _strings.previewEmpty,
        mutedColor: palette.mutedText,
        lineColor: palette.border,
        controller: controller,
        padding: padding ?? EdgeInsets.zero,
      ),
    );
  }

  Future<void> _showPreviewDialog() {
    final strings = _strings;
    return showDialog<void>(
      context: context,
      builder: (context) {
        final palette = _palette;
        final size = MediaQuery.sizeOf(context);
        return Dialog(
          insetPadding: const EdgeInsets.all(12),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 680,
            height: size.height * .9,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 6, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.previewTitle,
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: strings.close,
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.close_rounded, color: palette.text),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: palette.line),
                Expanded(
                  child: ColoredBox(
                    color: palette.backgroundSecondary,
                    child: _preview(
                      padding: EdgeInsets.symmetric(
                        horizontal: size.width < 480 ? 12 : 28,
                        vertical: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Place le curseur à l'endroit désigné par un message d'erreur.
  void _focusIssue(String raw) {
    final text = _manualTextController.text;
    TextSelection? selection;
    final verse = RegExp(r'\[FR-VERSE\] verset (\d+)').firstMatch(raw);
    final line = RegExp(r'Texte saisi, ligne (\d+)').firstMatch(raw);
    if (verse != null) {
      final number = int.parse(verse.group(1)!);
      final found = locateSourceVerses(
        text,
        language: _documentLanguageController.text,
      ).where((entry) => entry.number == number);
      if (found.isNotEmpty) {
        selection = TextSelection(
          baseOffset: found.first.start,
          extentOffset: found.first.end,
        );
      }
    } else if (line != null) {
      final target = int.parse(line.group(1)!);
      var start = 0;
      for (var current = 1; current < target; current++) {
        final next = text.indexOf('\n', start);
        if (next < 0) {
          start = -1;
          break;
        }
        start = next + 1;
      }
      if (start >= 0) {
        var end = text.indexOf('\n', start);
        if (end < 0) end = text.length;
        selection = TextSelection(baseOffset: start, extentOffset: end);
      }
    }
    if (selection != null) {
      _manualTextController.selection = selection;
      _manualTextFocus.requestFocus();
      return;
    }
    if (raw.startsWith('Titre du chapitre')) {
      _titleFocus.requestFocus();
    } else if (raw.contains('Sous-titre') ||
        raw.contains('[TITLE-IN-SUBTITLE]')) {
      _subtitleFocus.requestFocus();
    }
  }

  ChapterInput _chapterInput() {
    return ChapterInput(
      title: _chapterTitleController.text,
      subtitle: _subtitleController.text,
      similarChapters: _similarChaptersController.text,
      language: _documentLanguageController.text,
      sources: [
        if (_manualTextController.text.trim().isNotEmpty)
          DocumentSource(
            name: 'Texte saisi',
            text: _normalizeWebText(_manualTextController.text),
            isImportedDocx: _officeSelectionImported,
          ),
        ..._fileSources,
      ],
    );
  }

  String _normalizeWebText(String text) {
    if (!kIsWeb) {
      return text;
    }

    return _removeTelegramNames(text);
  }

  static String _removeTelegramNames(String text) {
    const handlePattern = r'(?:(?<=^)|(?<=[\s:;,\(\[\{]))@[A-Za-z0-9_]{5,32}';
    final handleRegExp = RegExp(handlePattern, caseSensitive: false);
    final linkRegExp = RegExp(
      r'\b(?:https?://)?(?:t\.me|telegram\.me)/[A-Za-z0-9_]{5,32}\b',
      caseSensitive: false,
    );

    final cleaned = text
        .replaceAll(linkRegExp, '')
        .replaceAll(handleRegExp, '')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');

    return cleaned;
  }

  Future<_ReferenceCheckResult> _compareWithFrenchReference(
    ChapterInput input,
    ParsedDocument document,
  ) async {
    final chapterNumber = DocxBuilder.extractKacouChapterNumber(input.title);
    if (chapterNumber == null) {
      return _ReferenceCheckResult.error(
        _strings.referenceTitleNumberMissing(),
      );
    }

    late final SermonReferenceResult reference;
    try {
      reference = await _referenceService.fetchFrenchParagraphCount(
        chapterNumber,
      );
    } catch (error) {
      return _ReferenceCheckResult.error(
        _strings.referenceUnavailable(chapterNumber, error),
      );
    }

    final localCount = DocxBuilder.paragraphCount(document);
    final errors = <String>[];
    if (document.similarChapters == null &&
        input.similarChapters.trim().isEmpty &&
        reference.similarChapters != null) {
      errors.add(
        _strings.similarChaptersOnlineMissing(reference.similarChapters!),
      );
    }
    if (localCount != reference.paragraphCount) {
      errors.add(
        _strings.paragraphCountMismatch(
          chapter: chapterNumber,
          localCount: localCount,
          referenceCount: reference.paragraphCount,
        ),
      );
    }
    final dateNotices = <String>[];
    errors.addAll(
      compareFrenchConsistency(
        document,
        reference,
        language: input.language,
        notices: dateNotices,
      ),
    );
    if (errors.isNotEmpty) {
      return _ReferenceCheckResult.errors(errors);
    }

    final referenceMessage = _strings.referenceOk(
      chapter: chapterNumber,
      paragraphCount: localCount,
    );
    final dateMessage = dateNotices.isEmpty
        ? _strings.subtitleDatesVerified
        : dateNotices.map(_strings.issue).join('\n');
    return _ReferenceCheckResult.ok(
      '$referenceMessage\n$dateMessage\n${_strings.referencesPreserved}',
    );
  }

  Future<ShareResult> _shareGeneratedFile(
    String fileName,
    Uint8List bytes,
  ) async {
    if (kIsWeb) {
      return ShareResult.unavailable;
    }

    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);

    return _shareDocumentPathOverride(file.path);
  }

  Future<ShareResult> _shareDocumentPathOverride(String path) async {
    return SharePlus.instance.share(
      ShareParams(
        title: _strings.appTitle,
        sharePositionOrigin: _shareOrigin(),
        files: [XFile(path, mimeType: _docxMimeType)],
      ),
    );
  }

  Future<void> _exportCloudCopy(String name, Uint8List bytes) async {
    final path = await FilePicker.saveFile(
      dialogTitle: _strings.saveDialogTitle,
      fileName: name,
      type: FileType.custom,
      allowedExtensions: const ['docx'],
      bytes: bytes,
    );
    if (!kIsWeb && path != null) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
  }

  Future<void> _shareCloudCopy(String name, Uint8List bytes) async {
    try {
      final ShareResult result;
      if (kIsWeb) {
        result = await SharePlus.instance.share(
          ShareParams(
            title: name,
            downloadFallbackEnabled: false,
            sharePositionOrigin: _shareOrigin(),
            files: [XFile.fromData(bytes, mimeType: _docxMimeType, name: name)],
          ),
        );
      } else {
        result = await _shareGeneratedFile(name, bytes);
      }
      _setShareResult(result);
    } catch (_) {
      _setStatus(_strings.browserFileShareUnavailable);
    }
  }

  void _importCloudCopy(String name, Uint8List bytes) {
    final text = DocxBuilder.extractTextFromDocx(bytes);
    if (text.trim().isEmpty) {
      throw const FormatException(
        'Ce fichier Word ne contient pas de texte exploitable.',
      );
    }
    _invalidateEditedText();
    setState(
      () => _addFileSource(
        DocumentSource(name: name, text: text, isImportedDocx: true),
      ),
    );
    _draftChanged();
  }

  void _removeSource(DocumentSource source) {
    final index = _fileSources.indexOf(source);
    if (index < 0) return;
    _invalidateEditedText();
    setState(() {
      _fileSources.removeAt(index);
      final controller = _fileSourceControllers.removeAt(index);
      controller.dispose();
    });
    _draftChanged();
  }

  Future<void> _clearAll() async {
    try {
      await _drafts?.flush();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _draftLabel(
                'Le brouillon actuel n’a pas été enregistré. Réessayez avant de l’effacer.',
                'The current draft was not saved. Retry before clearing it.',
                'El borrador actual no se guardó. Reintente antes de borrarlo.',
                'O rascunho atual não foi salvo. Tente novamente antes de apagá-lo.',
              ),
            ),
          ),
        );
      }
      return;
    }
    _applyingDraft = true;
    setState(() {
      _chapterTitleController.clear();
      _subtitleController.clear();
      _similarChaptersController.clear();
      _documentLanguageController.clear();
      _personNameController.clear();
      _fileNameController.text = 'document_genere';
      _manualTextController.clear();
      _downloadUrlController.clear();
      _clearFileSources();
      _cloudDocument = null;
      _status = null;
      _aiReview = null;
      _issueMessages = const [];
      _generatedPath = null;
      _libraryPath = null;
    });
    _applyingDraft = false;
    _draftChanged();
    try {
      await _drafts?.flush();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_drafts?.loading == true) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final strings = _strings;
    final theme = Theme.of(context);
    final palette = _palette;
    final platformDesign = PlatformDesign.current();
    final pageTheme = theme.copyWith(
      scaffoldBackgroundColor: palette.background,
      platform: platformDesign.platform,
      textTheme: theme.textTheme.copyWith(
        displaySmall: theme.textTheme.displaySmall?.copyWith(
          color: palette.text,
          fontSize: 34,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
          height: 1.08,
        ),
        headlineSmall: theme.textTheme.headlineSmall?.copyWith(
          color: palette.text,
          fontSize: 25,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
          height: 1.15,
        ),
        titleLarge: theme.textTheme.titleLarge?.copyWith(
          color: palette.text,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          height: 1.25,
        ),
        titleMedium: theme.textTheme.titleMedium?.copyWith(
          color: palette.text,
          fontSize: platformDesign.sectionTitleSize,
          fontWeight: FontWeight.w700,
          height: 1.3,
        ),
        bodyLarge: theme.textTheme.bodyLarge?.copyWith(
          color: palette.inputText,
          fontSize: platformDesign.bodyFontSize,
          height: 1.55,
        ),
        bodyMedium: theme.textTheme.bodyMedium?.copyWith(
          color: palette.inputText,
          fontSize: platformDesign.bodyFontSize,
          height: 1.55,
        ),
        labelLarge: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: .1,
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: TextStyle(
          color: palette.inputText,
          fontSize: platformDesign.isAppleMobile ? 16 : 14,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.text,
          minimumSize: Size(0, platformDesign.isDesktop ? 38 : 44),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.text,
          disabledForegroundColor: palette.mutedText.withValues(alpha: .65),
          minimumSize: Size(0, platformDesign.isDesktop ? 40 : 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
          side: BorderSide(color: palette.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(platformDesign.buttonRadius),
          ),
        ),
      ),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: palette.input,
        contentPadding: EdgeInsets.symmetric(
          horizontal: platformDesign.isDesktop ? 14 : 16,
          vertical: platformDesign.isDesktop ? 12 : 14,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(platformDesign.controlRadius),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(platformDesign.controlRadius),
          borderSide: BorderSide(color: palette.accent, width: 2),
        ),
        labelStyle: TextStyle(
          color: palette.inputHint,
          fontSize: platformDesign.isAppleMobile ? 14 : 13,
          height: 1.4,
        ),
        hintStyle: TextStyle(
          color: palette.inputHint,
          fontSize: platformDesign.isAppleMobile ? 16 : 14,
          height: 1.4,
        ),
        prefixIconColor: palette.inputHint,
        suffixIconColor: palette.inputHint,
        helperMaxLines: 3,
        helperStyle: TextStyle(
          color: palette.mutedText,
          fontSize: 12,
          height: 1.5,
        ),
        floatingLabelStyle: TextStyle(
          color: palette.text,
          backgroundColor: palette.surfaceStrong,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    final layoutWidth = MediaQuery.sizeOf(context).width;
    final compact = layoutWidth < platformDesign.wideLayoutBreakpoint;
    final generateButton = _GenerateButton(
      palette: palette,
      isGenerating: _isGenerating,
      label: strings.generate,
      onPressed: _generate,
    );

    return Theme(
      data: pageTheme,
      child: _PaletteScope(
        palette: palette,
        child: Scaffold(
          backgroundColor: palette.background,
          bottomNavigationBar: compact
              ? SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      platformDesign.isAppleMobile ? 12 : 14,
                      8,
                      platformDesign.isAppleMobile ? 12 : 14,
                      8,
                    ),
                    child: GlassSurface(
                      tint: palette.surfaceStrong,
                      radius: platformDesign.isAppleMobile ? 22 : 18,
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_status != null) ...[
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 120),
                              child: SingleChildScrollView(
                                child: _issueMessages.isNotEmpty
                                    ? _IssueIndex(
                                        rawIssues: _issueMessages,
                                        onIssueTap: _focusIssue,
                                        issues: _issueMessages
                                            .map(strings.issue)
                                            .toList(),
                                        title: strings.issues,
                                        status: _status!,
                                      )
                                    : _StatusMessage(text: _status!),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          generateButton,
                        ],
                      ),
                    ),
                  ),
                )
              : null,
          body: SafeArea(
            child: Stack(
              children: [
                if (_auraMode)
                  Positioned.fill(
                    child: _AuroraBackground(
                      animation: _ambientController,
                      palette: palette,
                      platformDesign: platformDesign,
                    ),
                  ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide =
                        constraints.maxWidth >=
                        platformDesign.wideLayoutBreakpoint;
                    final inputPanel = _InputPanel(
                      strings: strings,
                      chapterTitleController: _chapterTitleController,
                      subtitleController: _subtitleController,
                      similarChaptersController: _similarChaptersController,
                      manualTextController: _manualTextController,
                      fileSources: _fileSources,
                      fileSourceControllers: _fileSourceControllers,
                      onRemoveSource: _removeSource,
                      editingEnabled: !_isGenerating && !_isDownloading,
                      verseIssues: _issueMessages,
                      downloadUrlController: _downloadUrlController,
                      documentLanguageController: _documentLanguageController,
                      onLanguageSelected: (language) {
                        setState(() {
                          _documentLanguageController.text =
                              language?.name ?? '';
                        });
                      },
                      isDownloading: _isDownloading,
                      onPickFiles: _pickFiles,
                      onDownloadText: _downloadTextFromUrl,
                      palette: palette,
                      titleFocusNode: _titleFocus,
                      subtitleFocusNode: _subtitleFocus,
                      manualTextFocusNode: _manualTextFocus,
                    );
                    final threeColumns = wide && constraints.maxWidth >= 1320;
                    final editor = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!threeColumns)
                          Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: OutlinedButton.icon(
                                onPressed: _showPreviewDialog,
                                icon: const Icon(
                                  Icons.description_outlined,
                                  size: 18,
                                ),
                                label: Text(strings.previewTitle),
                              ),
                            ),
                          ),
                        if (_drafts != null) _draftPanel(),
                        inputPanel,
                      ],
                    );
                    final previewColumn = threeColumns
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(2, 0, 0, 6),
                                child: Row(
                                  children: [
                                    Text(
                                      strings.previewShort,
                                      style: TextStyle(
                                        color: palette.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'A4 · Arial 12',
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: strings.previewTitle,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _showPreviewDialog,
                                      icon: Icon(
                                        Icons.open_in_full_rounded,
                                        size: 18,
                                        color: palette.mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                height: math.max(
                                  420,
                                  MediaQuery.sizeOf(context).height - 150,
                                ),
                                child: _preview(
                                  padding: const EdgeInsets.only(bottom: 24),
                                ),
                              ),
                            ],
                          )
                        : null;
                    final settings = _SettingsPanel(
                      strings: strings,
                      fileNameController: _fileNameController,
                      personNameController: _personNameController,
                      sources: _fileSources,
                      status: wide ? _status : null,
                      isGenerating: _isGenerating,
                      showGenerateButton: wide,
                      aiReview: _aiReview,
                      isAiReviewing: _isAiReviewing,
                      onReviewWithAi: _reviewWithAi,
                      issues: _issueMessages.map(strings.issue).toList(),
                      rawIssues: _issueMessages,
                      onIssueTap: _focusIssue,
                      generatedPath: _generatedPath,
                      libraryPath: _libraryPath,
                      cloudPanel: CloudPanel(
                        document: _cloudDocument,
                        onImport: _importCloudCopy,
                        onPickFiles: _pickFiles,
                        onExport: _exportCloudCopy,
                        onShare: _shareCloudCopy,
                        textColor: palette.text,
                        mutedColor: palette.mutedText,
                        accent: palette.accent,
                        surface: palette.surfaceStrong,
                        locale: strings.language.name,
                      ),
                      onOpenGenerated: _openGeneratedDocument,
                      onShareGenerated: _shareDocumentPath,
                      documentReady: _cloudDocument != null,
                      onShareLatest: _shareLatestDocument,
                      onDownloadForWord: _downloadLatestForWord,
                      onOpenWordAddIn: _openWordAddIn,
                      onOpenBrowserExtension: _openBrowserExtension,
                      onOpenPdfStudio: _openPdfStudio,
                      onOpenBrochure: _openBrochure,
                      onOpenStudio: _openStudio,
                      onOpenLibraryFolder: _openLibraryFolder,
                      onGenerate: _generate,
                      onRemoveSource: _removeSource,
                      palette: palette,
                    );

                    final horizontalPadding = platformDesign.horizontalInset(
                      constraints.maxWidth,
                    );
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        platformDesign.pageTopInset,
                        horizontalPadding,
                        platformDesign.pageTopInset + 8,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: threeColumns
                                ? 1720
                                : platformDesign.contentMaxWidth,
                          ),
                          child: _PageEntrance(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                GlassSurface(
                                  tint: palette.surfaceStrong,
                                  radius: platformDesign.toolbarRadius,
                                  padding: EdgeInsets.symmetric(
                                    horizontal:
                                        platformDesign.toolbarHorizontalPadding,
                                    vertical:
                                        platformDesign.toolbarVerticalPadding,
                                  ),
                                  child: _CompactTopBar(
                                    strings: strings,
                                    language: _language,
                                    onLanguageChanged: (language) {
                                      setState(() {
                                        _language = language;
                                        _status = _issueMessages.isEmpty
                                            ? null
                                            : _strings.validationErrors(
                                                _issueMessages,
                                              );
                                        _aiReview = null;
                                      });
                                      widget.onLanguageChanged?.call(language);
                                      _draftChanged();
                                    },
                                    onClear: _clearAll,
                                    designMode: _designMode,
                                    onDesignModeChanged: _changeDesignMode,
                                    documentTitle: _chapterTitleController,
                                    palette: palette,
                                    platformDesign: platformDesign,
                                  ),
                                ),
                                SizedBox(height: platformDesign.sectionGap),
                                if (_showReleaseNotice) ...[
                                  ReleaseNotice(
                                    version: _appVersion,
                                    locale: strings.language.name,
                                    onDismiss: () => setState(
                                      () => _showReleaseNotice = false,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                if (_availableUpdateVersion != null) ...[
                                  _AnimatedUpdateBanner(
                                    buttonLabel:
                                        '${strings.updateNow} — v$_availableUpdateVersion',
                                    accent: platformDesign.accent,
                                    radius: platformDesign.buttonRadius,
                                    onUpdate: _openUpdateDownload,
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 420),
                                  reverseDuration: const Duration(
                                    milliseconds: 220,
                                  ),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  layoutBuilder: (current, previous) => Stack(
                                    alignment: Alignment.topCenter,
                                    children: <Widget>[...previous, ?current],
                                  ),
                                  child: wide
                                      ? Row(
                                          key: ValueKey(_designMode),
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (previewColumn != null) ...[
                                              Expanded(flex: 11, child: editor),
                                              const SizedBox(width: 24),
                                              Expanded(
                                                flex: 9,
                                                child: previewColumn,
                                              ),
                                              const SizedBox(width: 24),
                                              Expanded(
                                                flex: 7,
                                                child: settings,
                                              ),
                                            ] else ...[
                                              Expanded(flex: 7, child: editor),
                                              SizedBox(
                                                width: platformDesign.isDesktop
                                                    ? 28
                                                    : 20,
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: settings,
                                              ),
                                            ],
                                          ],
                                        )
                                      : Column(
                                          key: ValueKey('mobile-$_designMode'),
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            editor,
                                            const SizedBox(height: 16),
                                            settings,
                                          ],
                                        ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  strings.versionLabel,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: palette.mutedText,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AuroraBackground extends StatelessWidget {
  const _AuroraBackground({
    required this.animation,
    required this.palette,
    required this.platformDesign,
  });

  final Animation<double> animation;
  final DesignPalette palette;
  final PlatformDesign platformDesign;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final value = animation.value;
        final lightCanvas = palette.background.computeLuminance() > .5;
        final mobileGlow = platformDesign.isAppleMobile;
        final glowOpacity = lightCanvas
            ? (mobileGlow ? .07 : .045)
            : (mobileGlow ? .17 : .28);
        final platformTint = platformDesign.accent.withValues(
          alpha: lightCanvas ? .05 : (mobileGlow ? .1 : .16),
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1 + value * 0.35, -1),
              end: Alignment(1 - value * 0.2, 1),
              colors: [
                palette.background,
                palette.backgroundSecondary,
                lightCanvas || platformDesign.isAppleMobile
                    ? Color.alphaBlend(platformTint, palette.accentSecondary)
                    : palette.accentSecondary,
                palette.background,
              ],
              stops: const [0, 0.34, 0.7, 1],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                left: -120 + value * 90,
                bottom: -180 + value * 50,
                child: _GlowOrb(
                  size: lightCanvas ? 340 : (mobileGlow ? 380 : 520),
                  color: palette.accent.withValues(alpha: glowOpacity),
                ),
              ),
              Positioned(
                right: -150 + value * 70,
                top: -130 + value * 55,
                child: _GlowOrb(
                  size: lightCanvas ? 320 : (mobileGlow ? 360 : 500),
                  color: platformDesign.isWindows
                      ? platformDesign.accent.withValues(
                          alpha: lightCanvas ? .035 : .22,
                        )
                      : palette.accentSecondary.withValues(
                          alpha: lightCanvas
                              ? glowOpacity
                              : (mobileGlow ? .16 : .3),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}

class _CompactTopBar extends StatelessWidget {
  const _CompactTopBar({
    required this.strings,
    required this.language,
    required this.onLanguageChanged,
    required this.onClear,
    required this.designMode,
    required this.onDesignModeChanged,
    required this.palette,
    required this.platformDesign,
    this.documentTitle,
  });

  final AppStrings strings;
  final AppLanguage language;
  final ValueListenable<TextEditingValue>? documentTitle;
  final ValueChanged<AppLanguage> onLanguageChanged;
  final VoidCallback onClear;
  final DesignMode designMode;
  final ValueChanged<DesignMode> onDesignModeChanged;
  final DesignPalette palette;
  final PlatformDesign platformDesign;

  @override
  Widget build(BuildContext context) {
    final compactWidth = platformDesign.isDesktop ? 860.0 : 620.0;
    if (MediaQuery.sizeOf(context).width < compactWidth) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _BrandMark(size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  strings.appTitle,
                  style: TextStyle(
                    color: palette.text,
                    fontSize: platformDesign.isAppleMobile ? 18 : 20,
                    fontWeight: platformDesign.isAppleMobile
                        ? FontWeight.w700
                        : FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: strings.clear,
                onPressed: onClear,
                icon: Icon(Icons.restart_alt_rounded, color: palette.text),
              ),
              if (kIsWeb)
                InstallAppButton(
                  version: _appVersion,
                  color: palette.accent,
                  locale: strings.language.name,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _DesignModeControl(
                mode: designMode,
                strings: strings,
                palette: palette,
                onChanged: onDesignModeChanged,
              ),
              _LanguageControl(
                language: language,
                onChanged: onLanguageChanged,
                palette: palette,
              ),
            ],
          ),
        ],
      );
    }
    return Row(
      children: [
        const _BrandMark(size: 32),
        const SizedBox(width: 10),
        Text(
          strings.appTitle,
          style: TextStyle(
            color: palette.text,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -.1,
          ),
        ),
        Expanded(
          child: documentTitle == null
              ? const SizedBox.shrink()
              : ValueListenableBuilder<TextEditingValue>(
                  valueListenable: documentTitle!,
                  builder: (context, value, _) {
                    final title = value.text.trim();
                    if (title.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(
                        '/  $title',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(width: 12),
        _DesignModeControl(
          mode: designMode,
          strings: strings,
          palette: palette,
          onChanged: onDesignModeChanged,
        ),
        const SizedBox(width: 8),
        _LanguageControl(
          language: language,
          onChanged: onLanguageChanged,
          palette: palette,
        ),
        const SizedBox(width: 4),
        if (kIsWeb)
          InstallAppButton(
            version: _appVersion,
            color: palette.accent,
            locale: strings.language.name,
          ),
        IconButton(
          tooltip: strings.clear,
          onPressed: onClear,
          icon: Icon(Icons.restart_alt_rounded, color: palette.text),
        ),
      ],
    );
  }
}

class _LanguageControl extends StatelessWidget {
  const _LanguageControl({
    required this.language,
    required this.onChanged,
    required this.palette,
  });

  final AppLanguage language;
  final ValueChanged<AppLanguage> onChanged;
  final DesignPalette palette;

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    return Container(
      padding: EdgeInsets.only(
        left: platformDesign.isDesktop ? 12 : 10,
        right: 4,
      ),
      decoration: BoxDecoration(
        color: palette.input,
        borderRadius: BorderRadius.circular(platformDesign.buttonRadius),
        border: Border.all(color: palette.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<AppLanguage>(
          value: language,
          dropdownColor: palette.input,
          borderRadius: BorderRadius.circular(platformDesign.buttonRadius),
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: palette.inputText,
          ),
          style: TextStyle(
            color: palette.inputText,
            fontSize: platformDesign.isAppleMobile ? 14 : 13,
            fontWeight: FontWeight.w600,
          ),
          items: AppLanguage.values
              .map(
                (item) =>
                    DropdownMenuItem(value: item, child: Text(item.label)),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ),
    );
  }
}

class _DesignModeControl extends StatelessWidget {
  const _DesignModeControl({
    required this.mode,
    required this.strings,
    required this.palette,
    required this.onChanged,
  });

  final DesignMode mode;
  final AppStrings strings;
  final DesignPalette palette;
  final ValueChanged<DesignMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    return PopupMenuButton<DesignMode>(
      tooltip: strings.changeStyle,
      color: palette.surfaceStrong,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(platformDesign.nestedRadius),
      ),
      onSelected: onChanged,
      itemBuilder: (context) => DesignMode.values
          .map(
            (item) => PopupMenuItem(
              value: item,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    item == mode
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: palette.accent,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${strings.designLabel(item)} · ${strings.designDescription(item)}',
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: platformDesign.isDesktop ? 12 : 10,
          vertical: platformDesign.isDesktop ? 9 : 8,
        ),
        decoration: BoxDecoration(
          color: palette.surfaceStrong,
          borderRadius: BorderRadius.circular(platformDesign.buttonRadius),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              switch (mode) {
                DesignMode.edition => Icons.light_mode_outlined,
                DesignMode.nocturne => Icons.dark_mode_outlined,
                DesignMode.system => Icons.contrast_rounded,
                DesignMode.aura => Icons.auto_awesome_outlined,
              },
              color: palette.accent,
              size: 17,
            ),
            const SizedBox(width: 6),
            Text(
              strings.designLabel(mode),
              style: TextStyle(
                color: palette.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PageEntrance extends StatelessWidget {
  const _PageEntrance({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

class _AnimatedUpdateBanner extends StatefulWidget {
  const _AnimatedUpdateBanner({
    required this.buttonLabel,
    required this.accent,
    required this.radius,
    required this.onUpdate,
  });

  final String buttonLabel;
  final Color accent;
  final double radius;
  final VoidCallback onUpdate;

  @override
  State<_AnimatedUpdateBanner> createState() => _AnimatedUpdateBannerState();
}

class _AnimatedUpdateBannerState extends State<_AnimatedUpdateBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.97,
    upperBound: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: ScaleTransition(
        scale: _controller,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                widget.accent,
                Color.lerp(widget.accent, Colors.black, .18)!,
              ],
            ),
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: [
              BoxShadow(
                color: widget.accent.withValues(alpha: .16),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onUpdate,
              borderRadius: BorderRadius.circular(widget.radius),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 11,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.system_update_alt_rounded,
                      color: Colors.white,
                      size: 21,
                    ),
                    const SizedBox(width: 9),
                    Text(
                      widget.buttonLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.asset(
        'assets/brand/dnts-document.webp',
        width: size,
        height: size,
        fit: BoxFit.cover,
      ),
    );
  }
}

class _SectionCard extends StatefulWidget {
  const _SectionCard({
    required this.step,
    required this.icon,
    required this.title,
    required this.description,
    required this.child,
    required this.palette,
  });

  final String step;
  final IconData icon;
  final String title;
  final String description;
  final Widget child;
  final DesignPalette palette;

  @override
  State<_SectionCard> createState() => _SectionCardState();
}

class _SectionCardState extends State<_SectionCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  Timer? _startTimer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _startTimer?.cancel();
      _entrance.value = 1;
      _started = true;
      return;
    }
    if (_started) return;
    _started = true;
    final stepNumber = int.tryParse(widget.step) ?? 1;
    _startTimer = Timer(Duration(milliseconds: 60 * stepNumber), () {
      if (mounted) _entrance.forward();
    });
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = widget.palette;
    final platformDesign = PlatformDesign.current();
    final card = GlassSurface(
      tint: palette.surfaceStrong,
      radius: platformDesign.surfaceRadius,
      child: Padding(
        padding: EdgeInsets.all(platformDesign.panelPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  widget.step,
                  style: TextStyle(
                    color: palette.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .6,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: palette.text,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              widget.description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.mutedText,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            widget.child,
          ],
        ),
      ),
    );
    // Entrée : fondu et légère montée (transform et opacité seulement).
    return AnimatedBuilder(
      animation: _entrance,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_entrance.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 8),
            child: child,
          ),
        );
      },
      child: card,
    );
  }
}

class _InputPanel extends StatelessWidget {
  const _InputPanel({
    required this.strings,
    required this.chapterTitleController,
    required this.subtitleController,
    required this.similarChaptersController,
    required this.manualTextController,
    required this.fileSources,
    required this.fileSourceControllers,
    required this.onRemoveSource,
    required this.editingEnabled,
    required this.verseIssues,
    required this.downloadUrlController,
    required this.documentLanguageController,
    required this.onLanguageSelected,
    required this.isDownloading,
    required this.onPickFiles,
    required this.onDownloadText,
    required this.palette,
    this.titleFocusNode,
    this.subtitleFocusNode,
    this.manualTextFocusNode,
  });

  final AppStrings strings;
  final TextEditingController chapterTitleController;
  final TextEditingController subtitleController;
  final TextEditingController similarChaptersController;
  final TextEditingController manualTextController;
  final List<DocumentSource> fileSources;
  final List<TextEditingController> fileSourceControllers;
  final ValueChanged<DocumentSource> onRemoveSource;
  final bool editingEnabled;
  final List<String> verseIssues;
  final TextEditingController downloadUrlController;
  final TextEditingController documentLanguageController;
  final ValueChanged<KacouLanguage?> onLanguageSelected;
  final bool isDownloading;
  final VoidCallback onPickFiles;
  final VoidCallback onDownloadText;
  final DesignPalette palette;
  final FocusNode? titleFocusNode;
  final FocusNode? subtitleFocusNode;
  final FocusNode? manualTextFocusNode;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionCard(
          step: '01',
          icon: Icons.edit_note_rounded,
          title: strings.chapterDetails,
          description: strings.chapterDetailsDescription,
          palette: palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: chapterTitleController,
                focusNode: titleFocusNode,
                decoration: InputDecoration(
                  labelText: strings.chapterTitle,
                  hintText: strings.chapterTitleHint,
                  suffixIcon: Tooltip(
                    message: strings.chapterTitleLowercaseHelp,
                    triggerMode: TooltipTriggerMode.tap,
                    child: const Icon(Icons.info_outline_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: documentLanguageController,
                decoration: InputDecoration(
                  labelText: strings.documentLanguage,
                  hintText: strings.documentLanguageHint,
                  prefixIcon: const Icon(Icons.language_rounded),
                  suffixIcon: PopupMenuButton<KacouLanguage>(
                    tooltip: strings.chooseLanguage,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    onSelected: onLanguageSelected,
                    itemBuilder: (context) => _kacouLanguages
                        .map(
                          (language) => PopupMenuItem(
                            value: language,
                            child: Text(
                              strings.documentLanguageLabel(language),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: documentLanguageController,
                builder: (context, value, child) {
                  final language = value.text.toLowerCase();
                  final isChinese =
                      language.contains('chinois') ||
                      language.contains('chinese') ||
                      language.contains('zh');
                  return AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    child: isChinese
                        ? _ChineseStructureCard(
                            key: const ValueKey('chinese-format'),
                            strings: strings,
                            palette: palette,
                          )
                        : const SizedBox.shrink(key: ValueKey('other-format')),
                  );
                },
              ),
              const SizedBox(height: 8),
              ExpansionTile(
                key: const PageStorageKey('chapter-options'),
                maintainState: true,
                initiallyExpanded:
                    subtitleController.text.isNotEmpty ||
                    similarChaptersController.text.isNotEmpty,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 4, bottom: 4),
                textColor: palette.text,
                collapsedTextColor: palette.mutedText,
                iconColor: palette.accent,
                collapsedIconColor: palette.mutedText,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(
                  strings.optionalDetails,
                  style: TextStyle(fontSize: 14, color: palette.text),
                ),
                children: [
                  TextField(
                    controller: subtitleController,
                    focusNode: subtitleFocusNode,
                    decoration: InputDecoration(
                      labelText: strings.subtitle,
                      hintText: strings.subtitleHint,
                      errorText: verseIssues
                          .where(
                            (issue) =>
                                issue.startsWith('[TITLE-IN-SUBTITLE]') ||
                                issue.startsWith(
                                  '[FR-DATE] Sous-titre initial',
                                ),
                          )
                          .firstOrNull,
                      errorMaxLines: 5,
                      errorStyle: TextStyle(
                        color:
                            ThemeData.estimateBrightnessForColor(
                                  palette.surface,
                                ) ==
                                Brightness.dark
                            ? const Color(0xFFFFB4AB)
                            : const Color(0xFFB91C1C),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: similarChaptersController,
                    minLines: 1,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: strings.similarChapters,
                      hintText: strings.similarChaptersHint,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          step: '02',
          icon: Icons.article_outlined,
          title: strings.inputTitle,
          description: strings.contentDescription,
          palette: palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.text,
                  side: BorderSide(
                    color: palette.accent.withValues(alpha: .65),
                  ),
                ),
                onPressed: onPickFiles,
                icon: const Icon(Icons.upload_file_rounded),
                label: Text(strings.addFiles, textAlign: TextAlign.center),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: manualTextController,
                focusNode: manualTextFocusNode,
                enabled: editingEnabled,
                minLines: MediaQuery.sizeOf(context).width < 600 ? 6 : 12,
                maxLines: 24,
                textAlignVertical: TextAlignVertical.top,
                decoration: InputDecoration(
                  hintText: strings.inputHint,
                  alignLabelWithHint: true,
                ),
              ),
              VerseEditor(
                controller: manualTextController,
                foregroundColor: palette.text,
                languageController: documentLanguageController,
                locale: strings.language.name,
                enabled: editingEnabled,
                issues: verseIssues,
              ),
              if (fileSources.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  strings.importedFilesEditorTitle,
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  strings.importedFilesEditorDescription,
                  style: TextStyle(color: palette.mutedText, height: 1.4),
                ),
                const SizedBox(height: 12),
                for (var index = 0; index < fileSources.length; index++) ...[
                  _ImportedSourceEditor(
                    source: fileSources[index],
                    controller: fileSourceControllers[index],
                    languageController: documentLanguageController,
                    locale: strings.language.name,
                    enabled: editingEnabled,
                    issues: verseIssues,
                    onRemove: () => onRemoveSource(fileSources[index]),
                    removeLabel: strings.remove,
                    palette: palette,
                  ),
                  if (index != fileSources.length - 1)
                    const SizedBox(height: 14),
                ],
              ],
              const SizedBox(height: 8),
              ExpansionTile(
                key: const PageStorageKey('import-link'),
                maintainState: true,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 4, bottom: 4),
                textColor: palette.text,
                collapsedTextColor: palette.mutedText,
                iconColor: palette.accent,
                collapsedIconColor: palette.mutedText,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(
                  strings.importLink,
                  style: TextStyle(fontSize: 14, color: palette.text),
                ),
                children: [
                  TextField(
                    controller: downloadUrlController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: strings.urlLabel,
                      hintText: 'https://example.com/text.txt',
                      prefixIcon: const Icon(Icons.link_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.accentText,
                      ),
                      onPressed: isDownloading ? null : onDownloadText,
                      icon: isDownloading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_rounded),
                      label: Text(strings.downloadButton),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ImportedSourceEditor extends StatelessWidget {
  const _ImportedSourceEditor({
    required this.source,
    required this.controller,
    required this.languageController,
    required this.locale,
    required this.enabled,
    required this.issues,
    required this.onRemove,
    required this.removeLabel,
    required this.palette,
  });

  final DocumentSource source;
  final TextEditingController controller;
  final TextEditingController languageController;
  final String locale;
  final bool enabled;
  final List<String> issues;
  final VoidCallback onRemove;
  final String removeLabel;
  final DesignPalette palette;

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: palette.surfaceStrong.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(platformDesign.nestedRadius),
        border: Border.all(color: palette.accent.withValues(alpha: .25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  source.name,
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: enabled ? onRemove : null,
                icon: const Icon(Icons.remove_circle_outline, size: 18),
                label: Text(removeLabel),
              ),
            ],
          ),
          TextField(
            controller: controller,
            enabled: enabled,
            minLines: 4,
            maxLines: 16,
            textAlignVertical: TextAlignVertical.top,
            decoration: InputDecoration(
              labelText: source.name,
              alignLabelWithHint: true,
            ),
          ),
          VerseEditor(
            controller: controller,
            foregroundColor: palette.text,
            languageController: languageController,
            locale: locale,
            enabled: enabled,
            issues: issues,
            sourceName: source.name,
          ),
        ],
      ),
    );
  }
}

class _ChineseStructureCard extends StatelessWidget {
  const _ChineseStructureCard({
    super.key,
    required this.strings,
    required this.palette,
  });

  final AppStrings strings;
  final DesignPalette palette;

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(platformDesign.nestedRadius),
        border: Border.all(color: palette.accent.withValues(alpha: .4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.translate_rounded, color: palette.accent, size: 20),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.chineseStructureTitle,
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  strings.chineseStructureDescription,
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({
    required this.strings,
    required this.fileNameController,
    required this.personNameController,
    required this.sources,
    required this.status,
    required this.isGenerating,
    required this.showGenerateButton,
    required this.onGenerate,
    required this.onRemoveSource,
    required this.palette,
    required this.aiReview,
    required this.isAiReviewing,
    required this.onReviewWithAi,
    required this.issues,
    required this.generatedPath,
    required this.libraryPath,
    required this.cloudPanel,
    required this.onOpenGenerated,
    required this.onShareGenerated,
    required this.documentReady,
    required this.onShareLatest,
    required this.onDownloadForWord,
    required this.onOpenWordAddIn,
    required this.onOpenBrowserExtension,
    required this.onOpenPdfStudio,
    required this.onOpenBrochure,
    required this.onOpenStudio,
    required this.onOpenLibraryFolder,
    this.rawIssues = const [],
    this.onIssueTap,
  });

  final List<String> rawIssues;
  final ValueChanged<String>? onIssueTap;
  final AppStrings strings;
  final TextEditingController fileNameController;
  final TextEditingController personNameController;
  final List<DocumentSource> sources;
  final String? status;
  final bool isGenerating;
  final bool showGenerateButton;
  final VoidCallback onGenerate;
  final ValueChanged<DocumentSource> onRemoveSource;
  final DesignPalette palette;
  final String? aiReview;
  final bool isAiReviewing;
  final VoidCallback onReviewWithAi;
  final List<String> issues;
  final String? generatedPath;
  final String? libraryPath;
  final Widget cloudPanel;
  final VoidCallback onOpenGenerated;
  final VoidCallback onShareGenerated;
  final bool documentReady;
  final VoidCallback onShareLatest;
  final VoidCallback onDownloadForWord;
  final VoidCallback onOpenWordAddIn;
  final VoidCallback onOpenBrowserExtension;
  final VoidCallback onOpenPdfStudio;
  final VoidCallback onOpenBrochure;
  final VoidCallback onOpenStudio;
  final VoidCallback onOpenLibraryFolder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final platformDesign = PlatformDesign.current();

    return _SectionCard(
      step: '03',
      icon: Icons.auto_awesome_rounded,
      title: strings.output,
      description: strings.exportDescription,
      palette: palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: fileNameController,
            readOnly: true,
            decoration: InputDecoration(
              labelText: strings.fileName,
              helperText: strings.fileNameRule,
              helperMaxLines: 3,
              helperStyle: TextStyle(color: palette.mutedText),
              floatingLabelStyle: TextStyle(
                color: palette.text,
                backgroundColor: palette.surfaceStrong,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              prefixIcon: const Icon(Icons.description_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: personNameController,
            decoration: InputDecoration(
              labelText: strings.personName,
              hintText: strings.personNameHint,
              prefixIcon: const Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 16),
          if (showGenerateButton)
            _GenerateButton(
              palette: palette,
              isGenerating: isGenerating,
              label: strings.generate,
              onPressed: onGenerate,
            ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.sources,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${sources.length}',
                  style: TextStyle(
                    color: palette.accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (sources.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.surfaceStrong,
                borderRadius: BorderRadius.circular(
                  platformDesign.nestedRadius,
                ),
              ),
              child: Text(
                strings.noSources,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.mutedText,
                ),
                textAlign: TextAlign.center,
              ),
            )
          else
            ...sources.map(
              (source) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  tileColor: palette.surfaceStrong,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      PlatformDesign.current().controlRadius,
                    ),
                  ),
                  leading: Icon(Icons.article_outlined, color: palette.accent),
                  title: Text(
                    source.name,
                    style: TextStyle(color: palette.text),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    strings.words(_wordCount(source.text)),
                    style: TextStyle(color: palette.mutedText),
                  ),
                  trailing: IconButton(
                    tooltip: strings.remove,
                    onPressed: () => onRemoveSource(source),
                    icon: Icon(Icons.close_rounded, color: palette.mutedText),
                  ),
                ),
              ),
            ),
          if (status != null) ...[
            const SizedBox(height: 14),
            if (issues.isNotEmpty)
              _IssueIndex(
                rawIssues: rawIssues,
                onIssueTap: onIssueTap,
                issues: issues,
                title: strings.issues,
                status: status!,
              )
            else
              _StatusMessage(text: status!),
          ],
          const SizedBox(height: 14),
          if ((generatedPath != null || libraryPath != null) && !kIsWeb) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.text,
                side: BorderSide(color: palette.accent.withValues(alpha: .65)),
              ),
              onPressed: onOpenGenerated,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text(strings.openInWord),
            ),
            const SizedBox(height: 14),
          ],
          if (libraryPath != null && !kIsWeb) ...[
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: palette.surfaceStrong,
                borderRadius: BorderRadius.circular(
                  platformDesign.nestedRadius,
                ),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.folder_copy_outlined, color: palette.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          strings.localLibrary,
                          style: TextStyle(
                            color: palette.text,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    strings.localLibraryDescription,
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    libraryPath!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: palette.text,
                          side: BorderSide(
                            color: palette.accent.withValues(alpha: .65),
                          ),
                        ),
                        onPressed: onShareGenerated,
                        icon: const Icon(Icons.share_outlined, size: 17),
                        label: Text(strings.shareDocument),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: palette.text,
                          side: BorderSide(
                            color: palette.accent.withValues(alpha: .65),
                          ),
                        ),
                        onPressed: onOpenLibraryFolder,
                        icon: const Icon(Icons.folder_open_outlined, size: 17),
                        label: Text(strings.openFolder),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.surfaceStrong,
              borderRadius: BorderRadius.circular(platformDesign.nestedRadius),
              border: Border.all(color: palette.accent.withValues(alpha: .45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.ios_share_rounded, color: palette.accent),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        strings.shareAndWord,
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  strings.shareAndWordDescription,
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: documentReady ? onShareLatest : null,
                      icon: const Icon(Icons.share_outlined, size: 18),
                      label: Text(strings.shareDocument),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.text,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: .65),
                        ),
                      ),
                      onPressed: documentReady ? onDownloadForWord : null,
                      icon: const Icon(Icons.file_download_outlined, size: 18),
                      label: Text(
                        kIsWeb ? strings.downloadForWord : strings.openInWord,
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.text,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: .65),
                        ),
                      ),
                      onPressed: onOpenWordAddIn,
                      icon: const Icon(Icons.extension_outlined, size: 18),
                      label: Text(strings.wordAddIn),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.text,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: .65),
                        ),
                      ),
                      onPressed: onOpenBrowserExtension,
                      icon: const Icon(Icons.language_rounded, size: 18),
                      label: Text(strings.browserExtension),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.text,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: .65),
                        ),
                      ),
                      onPressed: onOpenPdfStudio,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('PDF Studio ↗'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.text,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: .65),
                        ),
                      ),
                      onPressed: onOpenBrochure,
                      icon: const Icon(Icons.auto_stories_outlined, size: 18),
                      label: const Text('Brochure d’impression'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.text,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: .65),
                        ),
                      ),
                      onPressed: onOpenStudio,
                      icon: const Icon(Icons.mic_none_rounded, size: 18),
                      label: const Text('Enregistrer l’audio ↗'),
                    ),
                  ],
                ),
                if (!documentReady) ...[
                  const SizedBox(height: 7),
                  Text(
                    strings.shareDownloadRequired,
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          cloudPanel,
          const SizedBox(height: 14),
          _AssistantPanel(
            strings: strings,
            palette: palette,
            review: aiReview,
            isReviewing: isAiReviewing,
            onReview: onReviewWithAi,
          ),
        ],
      ),
    );
  }
}

class _IssueIndex extends StatelessWidget {
  const _IssueIndex({
    required this.issues,
    required this.title,
    required this.status,
    this.rawIssues = const [],
    this.onIssueTap,
  });

  final List<String> issues;
  final String title;
  final String status;

  /// Messages d'origine (non traduits), pour retrouver la ligne fautive.
  final List<String> rawIssues;
  final ValueChanged<String>? onIssueTap;

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    final palette = _PaletteScope.of(context);
    final entries = issues.isEmpty ? [status] : issues;
    return _FeedbackEntrance(
      identity: status,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.badSoft,
          borderRadius: BorderRadius.circular(platformDesign.nestedRadius),
          border: Border.all(color: palette.bad.withValues(alpha: .3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.rule_rounded, color: palette.bad, size: 19),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: palette.bad,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '${entries.length}',
                  style: TextStyle(
                    color: palette.bad,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ...entries.asMap().entries.map((entry) {
              final raw = entry.key < rawIssues.length
                  ? rawIssues[entry.key]
                  : null;
              final tappable =
                  onIssueTap != null && raw != null && _issueTarget(raw);
              final row = Padding(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.key + 1}.',
                      style: TextStyle(
                        color: palette.bad,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        entry.value,
                        style: TextStyle(
                          color: palette.isDark
                              ? palette.text
                              : const Color(0xFF7A1F1A),
                          height: 1.35,
                        ),
                      ),
                    ),
                    if (tappable) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.arrow_outward_rounded,
                        size: 16,
                        color: palette.bad,
                      ),
                    ],
                  ],
                ),
              );
              if (!tappable) return row;
              return Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => onIssueTap!(raw),
                  child: row,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// Vrai si le message désigne un endroit précis du texte (ligne, verset, champ).
bool _issueTarget(String raw) => RegExp(
  r'ligne \d+|\[FR-VERSE\] verset \d+|^Titre du chapitre|Sous-titre|\[TITLE-IN-SUBTITLE\]',
).hasMatch(raw);

class _FeedbackEntrance extends StatelessWidget {
  const _FeedbackEntrance({required this.identity, required this.child});

  final String identity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(identity),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, progress, child) => Opacity(
        opacity: progress,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - progress)),
          child: child,
        ),
      ),
    );
  }
}

class _AssistantPanel extends StatelessWidget {
  const _AssistantPanel({
    required this.strings,
    required this.palette,
    required this.review,
    required this.isReviewing,
    required this.onReview,
  });

  final AppStrings strings;
  final DesignPalette palette;
  final String? review;
  final bool isReviewing;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surfaceStrong.withValues(alpha: .9),
        borderRadius: BorderRadius.circular(platformDesign.nestedRadius),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: palette.accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.assistant,
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'LOCAL',
                style: TextStyle(
                  color: palette.accent,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            strings.assistantDescription,
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: palette.text,
              side: BorderSide(color: palette.accent.withValues(alpha: .65)),
            ),
            onPressed: isReviewing ? null : onReview,
            icon: isReviewing
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.manage_search_rounded, size: 18),
            label: Text(strings.assistantRun),
          ),
          if (review != null) ...[
            const SizedBox(height: 10),
            SelectableText(
              review!,
              style: TextStyle(color: palette.text, fontSize: 12, height: 1.45),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                strings.assistantSetup,
                style: TextStyle(color: palette.mutedText, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bouton principal : plein, calme, sans pulsation.
/// Palette courante pour les widgets d'état (erreurs, statut).
class _PaletteScope extends InheritedWidget {
  const _PaletteScope({required this.palette, required super.child});

  final DesignPalette palette;

  static DesignPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PaletteScope>()?.palette ??
      DesignPalette.forMode(
        DesignMode.edition,
        platformDesign: PlatformDesign.current(),
      );

  @override
  bool updateShouldNotify(_PaletteScope oldWidget) =>
      oldWidget.palette != palette;
}

class _GenerateButton extends StatelessWidget {
  const _GenerateButton({
    required this.isGenerating,
    required this.label,
    required this.onPressed,
    required this.palette,
  });

  final bool isGenerating;
  final String label;
  final VoidCallback onPressed;
  final DesignPalette palette;

  @override
  Widget build(BuildContext context) {
    final platformDesign = PlatformDesign.current();
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: palette.accentText,
        disabledBackgroundColor: palette.accent.withValues(alpha: .55),
        disabledForegroundColor: palette.accentText,
        elevation: 0,
        minimumSize: Size.fromHeight(platformDesign.isAppleMobile ? 52 : 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      onPressed: isGenerating ? null : onPressed,
      icon: isGenerating
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: palette.accentText,
              ),
            )
          : const Icon(Icons.auto_fix_high_rounded, size: 20),
      label: Text(label),
    );
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isError = RegExp(
      r'(erreur|error|erro|correction|manquant|missing|falta|incorrect|impossible)',
      caseSensitive: false,
    ).hasMatch(text);
    final isWarning = RegExp(
      r'(detecte|detected|detectado|offline|hors connexion)',
      caseSensitive: false,
    ).hasMatch(text);
    final lines = text.split('\n');
    final title = lines.first.trim();
    final body = lines.skip(1).join('\n').trim();
    final palette = _PaletteScope.of(context);
    final background = isError
        ? palette.badSoft
        : isWarning
        ? palette.warnSoft
        : palette.okSoft;
    final foreground = isError
        ? palette.bad
        : isWarning
        ? palette.warn
        : palette.ok;
    final border = foreground;
    final icon = isError
        ? Icons.error_outline
        : isWarning
        ? Icons.report_problem_outlined
        : Icons.check_circle_outline;

    return _FeedbackEntrance(
      identity: text,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: background,
          border: Border(left: BorderSide(color: border, width: 5)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: foreground, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (body.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SelectableText(
                      body,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

int _wordCount(String text) {
  return text
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .length;
}

String _fileTitle(String fileName) {
  final dot = fileName.lastIndexOf('.');
  return dot <= 0 ? fileName : fileName.substring(0, dot);
}

String _normalizedFileName(String value) {
  final base = value
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
      .replaceAll(RegExp(r'\s+'), ' ');
  final name = base.isEmpty ? 'document_genere' : base;
  return name.toLowerCase().endsWith('.docx') ? name : '$name.docx';
}

String _automaticFileName({
  required int chapterNumber,
  required String language,
}) {
  final normalizedLanguage = _fileNamePart(language);
  return _normalizedFileName('KACOU $chapterNumber $normalizedLanguage');
}

String _fileNamePart(String value) {
  final normalized = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ');
  return normalized.isEmpty ? 'langue' : normalized;
}

bool _isVersionNewer(String candidate, String current) {
  final candidateParts = _versionParts(candidate);
  final currentParts = _versionParts(current);
  final length = candidateParts.length > currentParts.length
      ? candidateParts.length
      : currentParts.length;

  for (var index = 0; index < length; index++) {
    final candidatePart = index < candidateParts.length
        ? candidateParts[index]
        : 0;
    final currentPart = index < currentParts.length ? currentParts[index] : 0;
    if (candidatePart > currentPart) {
      return true;
    }
    if (candidatePart < currentPart) {
      return false;
    }
  }

  return false;
}

List<int> _versionParts(String value) {
  return value
      .split(RegExp(r'[.+-]'))
      .map((part) => int.tryParse(part) ?? 0)
      .toList(growable: false);
}

const _docxMimeType =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
