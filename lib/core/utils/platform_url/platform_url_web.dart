
import 'package:web/web.dart' as html;

void openUrlInNewTab(String url) {
  html.window.open(url, '_blank');
}
