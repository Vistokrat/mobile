import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'deck.dart' show brass, green, ivory;

const _surface = Color(0xff124438);
const _deep = Color(0xff061f1c);
const _gold = Color(0xffffcd64);
const _muted = Color(0xffb5d3c7);
const _rim = Color(0x35d3f7df);
const _shade = Color(0x66031310);

const tableSystemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemStatusBarContrastEnforced: false,
);

// The rim sits outside the face so a Container can change finish without
// changing the space available for its label or moving its hit target.
BoxDecoration claySurface({
  double radius = 24,
  bool inset = false,
  bool gold = false,
  bool pressed = false,
}) {
  final colors = gold
      ? inset || pressed
          ? const [Color(0xffdd9d3e), Color(0xfff9c258), Color(0xffffd681)]
          : const [Color(0xffffe39b), _gold, Color(0xffefb44a)]
      : inset
          ? const [_deep, Color(0xff0a3029), Color(0xff124137)]
          : pressed
              ? const [Color(0xff113c33), _surface, Color(0xff195244)]
              : const [Color(0xff266556), Color(0xff1a5346), _surface];
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: const Alignment(-.65, -1),
      end: const Alignment(.45, 1),
      colors: colors,
      stops: const [0, .52, 1],
    ),
    border: Border.all(
      strokeAlign: BorderSide.strokeAlignOutside,
      color: inset || pressed
          ? const Color(0x33041512)
          : gold ? const Color(0x86fff3c1) : _rim,
    ),
    boxShadow: inset
        ? const [
            BoxShadow(color: Color(0x2654b797), offset: Offset(0, 1.5)),
            BoxShadow(color: _shade, offset: Offset(-.5, -1), blurRadius: 2),
          ]
        : pressed
            ? const [BoxShadow(color: _shade, offset: Offset(0, 1), blurRadius: 2)]
            : [
                const BoxShadow(color: _shade, offset: Offset(1, 5), blurRadius: 8),
                BoxShadow(
                  color: gold ? const Color(0xffaa692b) : const Color(0xff062923),
                  offset: Offset(0, gold ? 4.0 : 2.0),
                ),
                BoxShadow(
                  color: gold ? const Color(0x80fff1c1) : const Color(0x3866c1a8),
                  offset: const Offset(-.5, -1),
                  blurRadius: 1.5,
                ),
              ],
  );
}

// A pale clay counter for the active suit, bid or score segment.
BoxDecoration clayPearl({double radius = 24}) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  gradient: const LinearGradient(
    begin: Alignment(-.55, -1), end: Alignment(.4, 1),
    colors: [Color(0xfffffcf1), ivory, Color(0xffefdcb7)],
    stops: [0, .52, 1],
  ),
  border: Border.all(
    strokeAlign: BorderSide.strokeAlignOutside, color: const Color(0x55fff9e6),
  ),
  boxShadow: const [
    BoxShadow(color: _shade, offset: Offset(1, 3), blurRadius: 4),
    BoxShadow(color: Color(0xff796d51), offset: Offset(0, 1.5)),
  ],
);

// Use Material's own state resolution. A screen can still override the
// background, shape or border of its special actions independently.
ButtonStyle _actionStyle({required bool filled}) => ButtonStyle(
  minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
  shape: const WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
  ),
  textStyle: const WidgetStatePropertyAll(
    TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w800, fontSize: 14),
  ),
  backgroundColor: WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.disabled)) return const Color(0xff123b33);
    if (states.contains(WidgetState.pressed)) {
      return filled ? const Color(0xffe7b554) : const Color(0xff0b342d);
    }
    return filled ? _gold : _surface;
  }),
  foregroundColor: WidgetStateProperty.resolveWith((states) =>
    states.contains(WidgetState.disabled)
        ? const Color(0xff88a99d) : filled ? _deep : ivory),
  side: filled ? null : WidgetStateProperty.resolveWith((states) =>
    BorderSide(color: states.contains(WidgetState.focused) ? brass : const Color(0x6666ae95))),
  shadowColor: const WidgetStatePropertyAll(_shade),
  elevation: WidgetStateProperty.resolveWith((states) =>
    states.contains(WidgetState.disabled) || states.contains(WidgetState.pressed)
        ? 0.0 : filled ? 3.0 : 1.5),
);

ThemeData clayTheme() => ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'Manrope',
  scaffoldBackgroundColor: green,
  colorScheme: const ColorScheme.dark(
    primary: brass, onPrimary: _deep, secondary: brass, onSecondary: _deep,
    secondaryContainer: brass, onSecondaryContainer: green,
    surface: green, onSurface: ivory, onSurfaceVariant: _muted,
    surfaceContainer: _surface, surfaceContainerHighest: Color(0xff1c5044),
    outline: Color(0xff71998a), outlineVariant: Color(0xff315f50),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: green, foregroundColor: ivory, surfaceTintColor: Colors.transparent,
    systemOverlayStyle: tableSystemBars,
    scrolledUnderElevation: 2, shadowColor: _shade,
  ),
  dividerTheme: const DividerThemeData(color: Color(0x309bc7b9)),
  filledButtonTheme: FilledButtonThemeData(style: _actionStyle(filled: true)),
  outlinedButtonTheme: OutlinedButtonThemeData(style: _actionStyle(filled: false)),
  cardTheme: const CardThemeData(
    color: _surface, elevation: 3, shadowColor: _shade,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: _rim),
      borderRadius: BorderRadius.all(Radius.circular(20)),
    ),
  ),
  chipTheme: ChipThemeData(
    backgroundColor: _surface, selectedColor: _gold,
    disabledColor: const Color(0xff133930),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(15))),
    elevation: 1.5, pressElevation: 0, shadowColor: _shade,
    selectedShadowColor: _shade, surfaceTintColor: Colors.transparent,
    side: const BorderSide(color: _rim), checkmarkColor: _deep,
    labelStyle: WidgetStateTextStyle.resolveWith((states) => TextStyle(
      fontWeight: FontWeight.w700,
      color: states.contains(WidgetState.disabled) ? _muted
          : states.contains(WidgetState.selected) ? _deep : ivory,
    )),
  ),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true, fillColor: Color(0xff082822),
    labelStyle: TextStyle(color: Color(0xffc7e0d5)),
    hintStyle: TextStyle(color: Color(0xff9abbb0)),
    floatingLabelStyle: TextStyle(color: brass),
    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(15))),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(15)),
      borderSide: BorderSide(color: Color(0x665c9784)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(15)),
      borderSide: BorderSide(color: brass, width: 1.5),
    ),
  ),
  dialogTheme: const DialogThemeData(
    backgroundColor: Color(0xff103d34), shadowColor: _shade, elevation: 9,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: _rim),
      borderRadius: BorderRadius.all(Radius.circular(26)),
    ),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: Color(0xff0c362e), surfaceTintColor: Colors.transparent,
    modalElevation: 8, shadowColor: _shade, dragHandleColor: Color(0xff679484),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
  ),
);
