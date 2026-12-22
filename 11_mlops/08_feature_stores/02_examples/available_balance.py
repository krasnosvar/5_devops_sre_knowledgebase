"""Синтетические остатки одного счёта. Время в часах одного дня."""
# В каждой строке время события, время публикации и новое значение.
events = [(8, 8, 20), (9, 11, 12)]


def balance_at(hour):
    # Поздняя загрузка может принести старое событие. Сортируем по времени
    # самого события только после отбора уже доступных записей.
    known = [row for row in events if row[0] <= hour and row[1] <= hour]
    return max(known, key=lambda row: row[:2])[2] if known else None


if __name__ == "__main__":
    for hour in (10, 12):
        naive = max(row for row in events if row[0] <= hour)[2]
        print(hour, "только по событию", naive, "по доступности", balance_at(hour))
    assert balance_at(7) is None
    assert balance_at(10) == 20 and balance_at(11) == 12
