import 'package:ascii_forge/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('app starts on the Image Studio', (tester) async {
    await tester.pumpWidget(const ForgeApp());
    expect(find.text('ascii forge'), findsOneWidget);
    expect(find.text('Image Studio'), findsWidgets);
    expect(find.textContaining('Open an image'), findsWidgets);
  });
}
