import 'package:elikas_mobile/features/map/presentation/widgets/map_base_layer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the street map goes through the server tile proxy, not OSM', () {
    final layer = mapBaseTileLayer(MapBaseLayer.street);
    expect(
      layer.urlTemplate,
      'https://e-likasligao.online/tiles/{z}/{x}/{y}.png',
    );
    expect(layer.urlTemplate, isNot(contains('tile.openstreetmap.org')));
    expect(appPackageName, 'com.example.elikas_mobile');
    // The proxy serves zoom 8 to 18; closer, zoom-18 tiles are enlarged.
    expect(layer.maxNativeZoom, 18);
  });

  test('satellite stays on Esri', () {
    expect(
      mapBaseTileLayer(MapBaseLayer.satellite).urlTemplate,
      contains('arcgisonline.com'),
    );
  });
}
