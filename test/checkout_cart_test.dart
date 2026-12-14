import 'package:comp_585_project/models/equipment.dart';
import 'package:comp_585_project/services/loan_service.dart';
import 'package:flutter_test/flutter_test.dart';

CheckoutUnit _selection(String id, String category) => (
  item: Equipment(
    id: 'item-$id',
    name: category,
    category: category,
    description: '',
    availableUnits: 1,
    totalUnits: 1,
  ),
  unit: EquipmentUnit(id: id, equipmentId: 'item-$id'),
);

List<CheckoutUnit> _cart() => [
  _selection('EQ-0001', 'Cameras'),
  _selection('EQ-0002', 'Audio Equipment'),
  _selection('EQ-0003', 'Tripods'),
  _selection('EQ-0004', 'Lighting Equipment'),
  _selection('EQ-0005', 'Adapters'),
];

void main() {
  test('a five-category cart is reviewed once and saved in order', () async {
    final cart = _cart();
    final actions = <String>[];

    await commitCheckoutCart(
      units: cart,
      reviewCart: (choices) async {
        expect(choices, cart);
        actions.add('review');
      },
      commitGroup: (choices) async {
        actions.add(choices.map((choice) => choice.unit.id).join(', '));
      },
    );

    expect(actions, [
      'review',
      'EQ-0001, EQ-0002',
      'EQ-0003, EQ-0004',
      'EQ-0005',
    ]);
  });

  test('legacy and current names still count as the same category', () async {
    await expectLater(
      commitCheckoutCart(
        units: [
          _selection('EQ-0001', 'Audio'),
          _selection('EQ-0002', 'Audio Equipment'),
          _selection('EQ-0003', 'Tripods'),
        ],
        reviewCart: (choices) async => fail('Invalid cart was reviewed.'),
        commitGroup: (choices) async => fail('Invalid cart was committed.'),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Select only one item from Audio Equipment.',
        ),
      ),
    );
  });

  test('a rejected review does not write any loans', () async {
    final unavailable = StateError('EQ-0005 is no longer available.');
    await expectLater(
      commitCheckoutCart(
        units: _cart(),
        reviewCart: (_) async => throw unavailable,
        commitGroup: (_) async => fail('Review failed before any commit.'),
      ),
      throwsA(same(unavailable)),
    );
  });

  test('a two-item cart is still submitted as one atomic group', () async {
    final cart = _cart().take(2).toList();
    final groups = <List<CheckoutUnit>>[];
    await commitCheckoutCart(
      units: cart,
      reviewCart: (_) async => fail('Two units do not need a separate review.'),
      commitGroup: (choices) async => groups.add(choices),
    );
    expect(groups, [cart]);
  });

  test(
    'a failed later group reports only the earlier confirmed units',
    () async {
      final cart = _cart();
      final unavailable = StateError('EQ-0003 is no longer available.');
      final attempted = <List<CheckoutUnit>>[];

      await expectLater(
        commitCheckoutCart(
          units: cart,
          reviewCart: (_) async {},
          commitGroup: (choices) async {
            attempted.add(choices);
            if (attempted.length == 2) throw unavailable;
          },
        ),
        throwsA(
          isA<PartialCheckoutException>()
              .having(
                (error) => error.completed,
                'completed',
                cart.take(2).toList(),
              )
              .having((error) => error.cause, 'cause', same(unavailable)),
        ),
      );
      expect(attempted, [cart.take(2).toList(), cart.skip(2).take(2).toList()]);
    },
  );
}
