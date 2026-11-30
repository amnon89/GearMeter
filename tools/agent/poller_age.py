"""AgeMixin: keeps the board's "In column" text field current (writes only when the label changes)."""
from age import age_label


class AgeMixin:
    def _column_ages(self, cards):
        labels = self.state.setdefault("age_labels", {})
        for c in cards:
            if not c.get("item_id") or c.get("status_ts") is None:
                continue
            try:
                label = age_label(self.now - c["status_ts"])
                key = str(c["number"])
                if labels.get(key) == label:
                    continue
                self.board.set_field(c["item_id"], "in_column", label)
                labels[key] = label
            except (ValueError, KeyError) as e:
                # field not on the project yet: one ledger entry per process, then stay quiet
                if not getattr(self, "_age_missing_logged", False):
                    self._age_missing_logged = True
                    self.ledger("age_error", card=c.get("number"), error=repr(e)[:200])
                return
            except Exception as e:
                try:
                    self.ledger("age_error", card=c.get("number"), error=repr(e)[:200])
                except Exception:
                    pass
