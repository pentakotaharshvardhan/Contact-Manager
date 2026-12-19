import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';

class AvatarWidget extends ConsumerStatefulWidget {
  final String avatarUrl;
  final String firstName;
  final String lastName;
  final double radius;

  const AvatarWidget({
    super.key,
    required this.avatarUrl,
    required this.firstName,
    required this.lastName,
    this.radius = 24,
  });

  @override
  ConsumerState<AvatarWidget> createState() => _AvatarWidgetState();
}

class _AvatarWidgetState extends ConsumerState<AvatarWidget> {
  static const List<Color> _avatarColors = [
    Color(0xFF00897B), // Teal
    Color(0xFF3949AB), // Indigo
    Color(0xFF5E35B1), // Deep Purple
    Color(0xFF1E88E5), // Blue
    Color(0xFF039BE5), // Light Blue
    Color(0xFF43A047), // Green
    Color(0xFFF4511E), // Deep Orange
    Color(0xFFD81B60), // Pink
    Color(0xFF6D4C41), // Brown
    Color(0xFF546E7A), // Blue Grey
  ];

  Uint8List? _decodedBytes;
  int _retryEpoch = 0;

  @override
  void initState() {
    super.initState();
    _decodeIfBase64();
  }

  @override
  void didUpdateWidget(covariant AvatarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarUrl != widget.avatarUrl) {
      _decodeIfBase64();
    }
  }

  void _decodeIfBase64() {
    _decodedBytes = null;
    if (widget.avatarUrl.startsWith('data:image')) {
      try {
        final base64String = widget.avatarUrl.split(',').last;
        _decodedBytes = base64Decode(base64String);
      } catch (_) {
        _decodedBytes = null;
      }
    }
  }

  bool get _isNetworkUrl {
    final url = widget.avatarUrl.trim();
    return url.startsWith('http://') || url.startsWith('https://');
  }

  Color _pickColor() {
    final seed = '${widget.firstName.trim()}${widget.lastName.trim()}';
    if (seed.isEmpty) return _avatarColors.first;
    final hash = seed.codeUnits.fold<int>(0, (acc, c) => acc * 31 + c);
    return _avatarColors[hash.abs() % _avatarColors.length];
  }

  String _initialFor(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '';
    return String.fromCharCodes(trimmed.runes.take(1)).toUpperCase();
  }

  String _getInitials() {
    final result =
        '${_initialFor(widget.firstName)}'
        '${_initialFor(widget.lastName)}';
    return result.isEmpty ? '?' : result;
  }

  Widget _buildInitialsFallback() {
    final size = widget.radius * 2;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: _pickColor(), shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        _getInitials(),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: widget.radius * 0.78,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.radius * 2;

    if (_isNetworkUrl) {
      ref.listen<AsyncValue<bool>>(connectivityStreamProvider, (prev, next) {
        final wasOffline = prev?.value != true;
        final isNowOnline = next.value == true;
        if (wasOffline && isNowOnline && mounted) {
          NetworkImage(widget.avatarUrl).evict();
          setState(() {
            _retryEpoch++;
          });
        }
      });
    }

    // 1. Local Base64 image (works 100% offline)
    if (_decodedBytes != null) {
      return ClipOval(
        child: Image.memory(
          _decodedBytes!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              _buildInitialsFallback(),
        ),
      );
    }

    // 2. Network image with offline/error initials fallback
    if (_isNetworkUrl) {
      final isOnline = ref.watch(connectivityStreamProvider).value;
      if (isOnline == false) {
        return _buildInitialsFallback();
      }

      return ClipOval(
        child: Image.network(
          widget.avatarUrl,
          key: ValueKey('${widget.avatarUrl}_$_retryEpoch'),
          width: size,
          height: size,
          fit: BoxFit.cover,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return _buildInitialsFallback();
          },
          errorBuilder: (context, error, stackTrace) =>
              _buildInitialsFallback(),
        ),
      );
    }

    // 3. Initials fallback when no image is set
    return _buildInitialsFallback();
  }
}
