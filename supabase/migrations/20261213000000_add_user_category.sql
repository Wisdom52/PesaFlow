-- PesaFlow: the category a user chose for a transaction.
-- Null means the category guessed from the message, in the category column, is used.

alter table public.transactions
  add column user_category text check (char_length(user_category) <= 50);
