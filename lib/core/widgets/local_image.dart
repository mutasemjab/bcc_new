import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

/// Image from a picked/saved local file. On the web app a "file" is a browser
/// blob URL, which loads like a network image.
ImageProvider localImageProvider(String path) => kIsWeb ? NetworkImage(path) : FileImage(File(path));
