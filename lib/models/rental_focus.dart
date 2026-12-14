enum RentalEntryKind { loan, pickup, waitlist }

/// A specific record to reveal in My Rentals. The kind disambiguates IDs
/// from different collections (in particular, a hold is keyed by unit ID).
typedef RentalFocus = ({RentalEntryKind kind, String id});
