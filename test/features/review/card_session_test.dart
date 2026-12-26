import 'package:borrd/features/review/card_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CardSession session;
  late List<String> ready;
  var gone = <String>{};

  void update() => session.update(ready, (id) => !gone.contains(id));

  void grade(int value) {
    ready.remove(session.current!.cardId);
    session.grade(value);
    update();
  }

  void goOn() {
    session.goOn();
    update();
  }

  setUp(() {
    session = CardSession();
    ready = ['a', 'b', 'c'];
    gone = {};
    update();
  });

  test('goes through the cards that are ready', () {
    expect(session.current!.cardId, 'a');
    expect((session.number, session.total(ready)), (1, 3));
    grade(3);
    expect(session.current!.cardId, 'b');
    expect((session.number, session.total(ready)), (2, 3));
    grade(3);
    grade(3);
    expect(session.current, isNull);
    expect(session.total(ready), 3);
  });

  test('the shown card stays when the queue changes its order', () {
    ready = ['c', 'b', 'a'];
    update();
    expect(session.current!.cardId, 'a');
  });

  test('a card comes back when it is ready again', () {
    grade(1);
    grade(3);
    grade(3);
    expect(session.current, isNull);
    ready = ['a'];
    update();
    expect(session.current!.cardId, 'a');
    expect(session.current!.grade, isNull);
    expect((session.number, session.total(ready)), (4, 4));
  });

  test('an earlier card keeps its grade until it is graded again', () {
    grade(3);
    session.back();
    update();
    expect(session.current!.cardId, 'a');
    expect(session.current!.grade, 3);
    goOn();
    expect(session.current!.cardId, 'b');
  });

  test('grading an earlier card returns to the first card without a grade', () {
    grade(3);
    grade(3);
    session
      ..back()
      ..back();
    session.grade(1);
    update();
    expect(session.current!.cardId, 'c');
  });

  test('cards passed over come back at the end, without extra places', () {
    goOn();
    expect(session.current!.cardId, 'b');
    grade(3);
    grade(3);
    expect(session.current!.cardId, 'a');
    expect((session.number, session.total(ready)), (3, 3));
    expect(session.canGoOn(ready), isFalse);
    grade(3);
    expect(session.current, isNull);
  });

  test('two cards passed over can be shown in turn', () {
    ready.remove('c');
    goOn();
    expect(session.current!.cardId, 'b');
    expect(session.canGoOn(ready), isTrue);
    goOn();
    expect(session.current!.cardId, 'a');
    goOn();
    expect(session.current!.cardId, 'b');
    expect(session.total(ready), 2);
  });

  test('going back from the end shows the last card', () {
    ready = ['a'];
    session = CardSession();
    update();
    grade(3);
    expect(session.current, isNull);
    session.back();
    expect(session.current!.cardId, 'a');
    expect(session.canGoOn(ready), isTrue);
  });

  test('deleted cards disappear, also the shown one', () {
    grade(3);
    gone = {'a', 'b'};
    ready = ['c'];
    update();
    expect(session.current!.cardId, 'c');
    expect((session.number, session.total(ready)), (1, 1));
    expect(session.canGoBack, isFalse);
  });
}
