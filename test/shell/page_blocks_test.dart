import 'package:borrd/data/models.dart';
import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/page_blocks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

BlockDef block(
  String key, {
  BlockSize size = BlockSize.small,
  bool startsHidden = false,
  bool private = false,
}) => BlockDef(
  key: key,
  title: key.toUpperCase(),
  defaultSize: size,
  startsHidden: startsHidden,
  private: private,
  builder: (_) => const SizedBox(),
);

List<String> keys(List<BlockDef> blocks) => [for (final b in blocks) b.key];

void main() {
  final blocks = [
    block('a'),
    block('b', size: BlockSize.medium),
    block('c'),
    block('d', startsHidden: true),
  ];
  PageBlocks view([PageLayout? layout, bool privateHidden = false]) =>
      PageBlocks('p', blocks, layout, privateHidden: privateHidden);

  test('without a layout everything is as the page defines it', () {
    expect(keys(view().shown), ['a', 'b', 'c']);
    expect(keys(view().hidden), ['d']);
    expect(view().sizeOf(blocks[1]), BlockSize.medium);
  });

  test('moves to the place of another block, in both directions', () {
    expect(keys(view(view().moveTo('a', 'c')).shown), ['b', 'c', 'a']);
    expect(keys(view(view().moveTo('c', 'a')).shown), ['c', 'a', 'b']);
  });

  test('moves one place past the next shown block', () {
    final layout = view().hide('b');
    expect(keys(view(view(layout).moveBy('a', 1)).shown), ['c', 'a']);
    expect(view().moveBy('a', -1), isNull);
    expect(view().moveBy('c', 1), isNull);
  });

  test('hides and shows, also blocks that start hidden', () {
    var layout = view().hide('a');
    expect(keys(view(layout).shown), ['b', 'c']);
    expect(keys(view(layout).hidden), ['a', 'd']);
    layout = view(layout).show('a');
    expect(keys(view(layout).shown), ['b', 'c', 'a']);
    layout = view(layout).show('d');
    expect(keys(view(layout).shown), ['b', 'c', 'a', 'd']);
    layout = view(layout).hide('b');
    expect(keys(view(view(layout).show('b')).shown), ['c', 'a', 'd', 'b']);
    layout = view(layout).show('b', first: true);
    expect(keys(view(layout).shown), ['b', 'c', 'a', 'd']);
  });

  test('hiding leaves the order alone', () {
    expect(view().hide('b').order, isEmpty);
    const stored = PageLayout(page: 'p', order: ['c', 'a']);
    expect(view(stored).hide('c').order, ['c', 'a']);
    expect(view(stored).hide('b').order, ['c', 'a']);
  });

  test('moving something does not show a block that starts hidden', () {
    expect(keys(view(view().moveTo('a', 'b')).hidden), ['d']);
  });

  test('keeps unknown blocks and sizes, and shows none of them', () {
    const stored = PageLayout(
      page: 'p',
      order: ['later', 'c', 'c', 'a'],
      sizes: {'later': 'XL', 'a': 'huge', 'c': 'L'},
      hidden: ['gone'],
    );
    final v = view(stored);
    expect(keys(v.shown), ['c', 'a', 'b']);
    expect(keys(v.hidden), ['d']);
    expect(v.sizeOf(blocks[0]), BlockSize.small);
    expect(v.sizeOf(blocks[2]), BlockSize.large);
    final next = v.resize('a', BlockSize.medium);
    expect(next.sizes, {'later': 'XL', 'a': 'M', 'c': 'L'});
    final moved = v.moveTo('a', 'c');
    expect(moved.order, ['later', 'a', 'c', 'b']);
    expect(moved.hidden, ['gone']);
  });

  test('private blocks are left out and keep their place', () {
    final blocks = [block('a'), block('x', private: true), block('c')];
    var v = PageBlocks('p', blocks, null, privateHidden: true);
    expect(keys(v.shown), ['a', 'c']);
    v = PageBlocks('p', blocks, v.moveTo('c', 'a'), privateHidden: false);
    expect(keys(v.shown), ['c', 'a', 'x']);
    v = PageBlocks('p', blocks, v.hide('x'), privateHidden: true);
    expect(v.hidden, isEmpty);
  });

  test('moves to the row above and below', () {
    final blocks = [
      for (final key in ['a', 'b', 'c']) block(key),
      block('wide', size: BlockSize.large),
      for (final key in ['d', 'e', 'f']) block(key),
    ];
    List<String>? moved(String key, {required bool down}) {
      final layout = PageBlocks('p', blocks, null).moveRow(key, 3, down: down);
      return layout == null
          ? null
          : keys(PageBlocks('p', blocks, layout).shown);
    }

    expect(moved('a', down: false), isNull);
    expect(moved('f', down: true), isNull);
    expect(moved('a', down: true), ['b', 'c', 'wide', 'a', 'd', 'e', 'f']);
    expect(moved('e', down: false), ['a', 'b', 'c', 'e', 'wide', 'd', 'f']);
    expect(moved('wide', down: true), ['a', 'b', 'c', 'd', 'e', 'f', 'wide']);
    expect(moved('wide', down: false), ['wide', 'a', 'b', 'c', 'd', 'e', 'f']);
  });
}
