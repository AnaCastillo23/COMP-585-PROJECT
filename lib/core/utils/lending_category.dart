/// Treat the legacy labels as the same lending categories as their new labels.
String lendingCategory(String category) => switch (category) {
  'Audio' => 'Audio Equipment',
  'Lighting' => 'Lighting Equipment',
  _ => category,
};
