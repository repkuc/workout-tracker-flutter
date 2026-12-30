import 'package:flutter_test/flutter_test.dart';
import 'package:workout_diary/services/record_check.dart';

import 'helpers/test_data.dart';

void main() {
  test('100 кг отмечен первым — потом 90 кг уже не рекорд', () {
    final sets = [
      makeSet('1', 8, 80, done: false),
      makeSet('2', 8, 90, done: false),
      makeSet('3', 8, 100, done: false),
    ];
    expect(isNewRecord(sets, '3', 80), isTrue);
    sets[2].isDone = true;
    expect(isNewRecord(sets, '2', 80), isFalse);
    sets[1].isDone = true;
    // Значок PR — только на 100 кг
    expect(isRecordSet(sets, '2', 80), isFalse);
    expect(isRecordSet(sets, '3', 80), isTrue);
  });

  test('настоящий рекорд: тяжелее истории и выполненных подходов', () {
    final sets = [makeSet('1', 8, 85), makeSet('2', 5, 95, done: false)];
    expect(isNewRecord(sets, '2', 80), isTrue);
    expect(isNewRecord(sets, '2', 0), isTrue);
  });

  test('не рекорд: равный вес, легче истории, без веса', () {
    final sets = [
      makeSet('1', 8, 100),
      makeSet('2', 8, 100, done: false),
      makeSet('3', 8, 0, done: false),
    ];
    expect(isNewRecord(sets, '2', 80), isFalse);
    expect(isNewRecord([makeSet('4', 8, 80, done: false)], '4', 80), isFalse);
    expect(isNewRecord([sets[2]], '3', 0), isFalse);
  });

  test('невыполненный тяжёлый подход не мешает рекорду', () {
    final sets = [
      makeSet('1', 8, 90, done: false),
      makeSet('2', 8, 120, done: false),
    ];
    expect(isNewRecord(sets, '1', 80), isTrue);
  });

  test('значок PR: при равном весе только на первом, без отметки нет', () {
    final sets = [makeSet('1', 8, 100), makeSet('2', 8, 100)];
    expect(isRecordSet(sets, '1', 80), isTrue);
    expect(isRecordSet(sets, '2', 80), isFalse);
    expect(isRecordSet(sets, '1', 100), isFalse);
    expect(isRecordSet([makeSet('3', 8, 100, done: false)], '3', 80), isFalse);
  });
}
