import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_log.dart';
import 'photo_filters.dart';

class FilterViewfinder extends StatefulWidget {
  const FilterViewfinder({
    super.key,
    required this.filter,
    required this.child,
    required this.onUnavailable,
  });

  static bool get supported => ui.ImageFilter.isShaderFilterSupported;

  final PhotoFilter filter;
  final Widget child;
  final VoidCallback onUnavailable;

  @override
  State<FilterViewfinder> createState() => _FilterViewfinderState();
}

class _FilterViewfinderState extends State<FilterViewfinder> {
  static final _identity = ui.ColorFilter.matrix(<double>[
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);
  final _programs = <String, Future<ui.FragmentProgram>>{};
  final _filters =
      <PhotoFilter, ({ui.FragmentShader shader, ui.ImageFilter filter})>{};

  @override
  void initState() {
    super.initState();
    _loadFilter();
  }

  @override
  void didUpdateWidget(FilterViewfinder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filter != widget.filter) _loadFilter();
  }

  Future<void> _loadFilter() async {
    final selected = widget.filter;
    if (!FilterViewfinder.supported ||
        selected == PhotoFilter.original ||
        _filters.containsKey(selected)) {
      return;
    }
    final recipe = selected.recipe;
    final asset = recipe == null ? 'photo_lut' : 'photo_recipe';
    ui.FragmentShader? shader;
    try {
      final program = await _programs.putIfAbsent(
        asset,
        () => ui.FragmentProgram.fromAsset('shaders/$asset.frag'),
      );
      if (!mounted || _filters.containsKey(selected)) return;
      final effect = shader = program.fragmentShader();
      if (recipe == null) {
        await _bindLut(effect, selected.lut!);
      } else {
        final uniforms = recipe.shaderUniforms;
        for (var i = 0; i < uniforms.length; i++) {
          // Input dimensions are set by ImageFilter.shader.
          effect.setFloat(i + 2, uniforms[i]);
        }
      }
      if (!mounted || _filters.containsKey(selected)) {
        effect.dispose();
        return;
      }
      final filter = ui.ImageFilter.shader(effect);
      setState(() => _filters[selected] = (shader: effect, filter: filter));
    } catch (e) {
      shader?.dispose();
      _programs.remove(asset);
      AppLog.error('viewfinder_filter_failed', e);
      if (mounted && widget.filter == selected) widget.onUnavailable();
    }
  }

  Future<void> _bindLut(ui.FragmentShader shader, String lut) async {
    final json = jsonDecode(
      await rootBundle.loadString('assets/filters/$lut.json'),
    ) as Map<String, dynamic>;
    final size = json['size'] as int;
    final rgba = Uint8List.fromList(
      (json['data'] as List)
          .map((channel) => ((channel as num) * 255).round())
          .toList(),
    );
    final decoded = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      size * size,
      size,
      ui.PixelFormat.rgba8888,
      decoded.complete,
    );
    final texture = await decoded.future;
    try {
      shader
        ..setFloat(2, size.toDouble())
        ..setImageSampler(1, texture);
    } finally {
      texture.dispose();
    }
  }

  @override
  void dispose() {
    for (final entry in _filters.values) {
      entry.shader.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!FilterViewfinder.supported) return widget.child;
    final filter = _filters[widget.filter]?.filter;
    return ImageFiltered(
      imageFilter: filter ?? _identity,
      enabled: filter != null,
      child: widget.child,
    );
  }
}
