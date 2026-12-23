import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Activity, ChevronDown, ChevronUp, ImagePlus, Pencil, Plus, Trash2, X } from 'lucide-react';
import {
  emptyNote, emptyPricing, formatPrice, knownCurrency, noteIn, parsePrice, pricingBody, pricingProblem,
  type GoldGroup, type GoldItem, type GoldLang, type ItemCurrency, type NoteDraft, type PriceMode, type PricingBody, type PricingDraft,
} from '../../lib/gold';
import type { LiveQuotes } from '../../lib/liveQuotes';
import LiveDot from '../price/LiveDot';
import PricingFields from '../price/PricingFields';
import Toggle from '../Toggle';
import NoteFields from './NoteFields';

export interface NewItemValues {
  nameEn: string;
  nameAr: string;
  nameCkb: string;
  pricing: PricingBody;
  currency: ItemCurrency;
  note: NoteDraft;
}

interface Props {
  group: GoldGroup;
  index: number;
  groupCount: number;
  /** Every group, for the "move to group" select. */
  groups: GoldGroup[];
  /** The page's currency, which a new product starts with. */
  pageCurrency: string;
  quotes: LiveQuotes;
  drafts: Record<string, string>;
  busy: boolean;
  onDraft: (itemId: string, value: string) => void;
  onMoveGroup: (dir: -1 | 1) => void;
  onEditGroup: () => void;
  onToggleGroup: () => void;
  onDeleteGroup: () => void;
  onMoveItem: (itemIndex: number, dir: -1 | 1) => void;
  onToggleItem: (item: GoldItem) => void;
  /** `mode` opens the editor with that way of pricing chosen. */
  onEditItem: (item: GoldItem, mode?: PriceMode) => void;
  onDeleteItem: (item: GoldItem) => void;
  onItemToGroup: (item: GoldItem, groupId: string) => void;
  /** Opens the file picker for this price's picture. */
  onPickItemImage: (item: GoldItem) => void;
  onRemoveItemImage: (item: GoldItem) => void;
  /** The price whose picture is uploading, if any. */
  uploadingItemId: string | null;
  /** Resolves to an error message, or null when added. */
  onAddItem: (values: NewItemValues) => Promise<string | null>;
}

const emptyNames = { nameEn: '', nameAr: '', nameCkb: '' };
const iconBtn = 'p-1.5 rounded text-gray-400 hover:text-white hover:bg-white/5 disabled:opacity-30 disabled:hover:bg-transparent';
const smallInput = 'w-full px-3 py-2 bg-[#0f172a] border border-[#334155] rounded text-sm text-white focus:outline-none focus:border-[#D4AF37]';

export default function GoldGroupCard(props: Props) {
  const { group, index, groupCount, groups, pageCurrency, quotes, drafts, busy } = props;
  const { t, i18n } = useTranslation();
  const [newItem, setNewItem] = useState(emptyNames);
  /** Null while its fields are not open. */
  const [note, setNote] = useState<NoteDraft | null>(null);
  const [pricingDraft, setPricing] = useState<PricingDraft>(emptyPricing);
  const pricing = { ...pricingDraft, currency: pricingDraft.currency ?? knownCurrency(pageCurrency) };
  const [addError, setAddError] = useState('');
  const [adding, setAdding] = useState(false);

  const otherGroups = groups.filter((g) => g.id !== group.id);

  const addItem = async (e: React.FormEvent) => {
    e.preventDefault();
    const nameEn = newItem.nameEn.trim();
    const priced = pricingBody(pricing);
    if (!nameEn) return setAddError(t('goldPrices.nameEnRequired'));
    if ('problem' in priced) return setAddError(pricingProblem(t, priced.problem, priced.near));
    if (!pricing.currency) return setAddError(t('goldPrices.chooseCurrency'));
    setAdding(true);
    setAddError('');
    const err = await props.onAddItem({ nameEn, nameAr: newItem.nameAr.trim(), nameCkb: newItem.nameCkb.trim(), pricing: priced.body, currency: pricing.currency, note: note ?? emptyNote });
    setAdding(false);
    if (err) return setAddError(err);
    setNewItem(emptyNames);
    setNote(null);
    // The next item is likely priced the same way.
    setPricing((p) => ({ ...emptyPricing, mode: p.mode, pair: p.pair, currency: p.currency }));
  };

  return (
    <div className={`bg-[#1e293b] rounded-xl border ${group.isActive ? 'border-[#334155]' : 'border-red-500/30'}`}>
      {/* Group header */}
      <div className="flex flex-wrap items-center gap-3 px-5 py-4 border-b border-[#334155]">
        <div className="w-1.5 h-7 rounded bg-[#D4AF37] shrink-0" />
        <div className="flex-1 min-w-[12rem]">
          <div className="flex flex-wrap items-center gap-2">
            <h3 className="font-semibold text-lg">{group.nameEn}</h3>
            {!group.isActive && (
              <span className="px-2 py-0.5 rounded text-xs bg-red-500/20 text-red-400">{t('goldPrices.hidden')}</span>
            )}
          </div>
          <p className="text-xs text-gray-400 mt-0.5 flex flex-wrap gap-x-3">
            <span dir="rtl">{group.nameAr || <span className="text-gray-600">{t('goldPrices.noArName')}</span>}</span>
            <span dir="rtl">{group.nameCkb || <span className="text-gray-600">{t('goldPrices.noCkbName')}</span>}</span>
          </p>
        </div>
        <div className="flex items-center gap-1">
          <Toggle
            checked={group.isActive}
            disabled={busy}
            onChange={props.onToggleGroup}
            title={group.isActive ? t('goldPrices.hideGroup') : t('goldPrices.showGroup')}
          />
          <button className={`${iconBtn} ms-2`} disabled={busy || index === 0} onClick={() => props.onMoveGroup(-1)} title={t('goldPrices.moveUp')}>
            <ChevronUp size={18} />
          </button>
          <button className={iconBtn} disabled={busy || index === groupCount - 1} onClick={() => props.onMoveGroup(1)} title={t('goldPrices.moveDown')}>
            <ChevronDown size={18} />
          </button>
          <button className={`${iconBtn} text-[#D4AF37]`} disabled={busy} onClick={props.onEditGroup} title={t('goldPrices.editGroup')}>
            <Pencil size={16} />
          </button>
          <button className={`${iconBtn} text-red-400 hover:text-red-300`} disabled={busy} onClick={props.onDeleteGroup} title={t('goldPrices.deleteGroup')}>
            <Trash2 size={16} />
          </button>
        </div>
      </div>

      {/* Prices */}
      <div className="divide-y divide-[#334155]/50">
        {group.items.length === 0 && (
          <p className="px-5 py-4 text-sm text-gray-500">{t('goldPrices.noItems')}</p>
        )}
        {group.items.map((item, i) => {
          const draft = drafts[item.id];
          const value = draft ?? String(item.price);
          const parsed = draft === undefined ? item.price : parsePrice(draft);
          const invalid = parsed === null;
          const changed = draft !== undefined && parsed !== item.price;
          const itemNote = noteIn(item, i18n.language as GoldLang);
          return (
            <div key={item.id} className={`flex flex-wrap items-center gap-3 px-5 py-3 ${item.isActive ? '' : 'opacity-60'}`}>
              {/* Picture for the app's card */}
              <div className="relative group/pic shrink-0">
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => props.onPickItemImage(item)}
                  title={item.imageUrl ? t('goldPrices.replaceItemPicture') : t('goldPrices.addItemPicture')}
                  className={`w-12 h-12 rounded-lg overflow-hidden flex items-center justify-center disabled:opacity-50 ${
                    item.imageUrl
                      ? 'border border-[#334155]'
                      : 'border border-dashed border-[#475569] text-gray-500 hover:text-[#D4AF37] hover:border-[#D4AF37]'
                  }`}
                >
                  {item.imageUrl ? (
                    <img src={item.imageUrl} alt="" className="w-full h-full object-cover" />
                  ) : (
                    <ImagePlus size={18} />
                  )}
                  {props.uploadingItemId === item.id && (
                    <span className="absolute inset-0 flex items-center justify-center bg-black/60 rounded-lg">
                      <span className="w-4 h-4 border-2 border-[#D4AF37] border-t-transparent rounded-full animate-spin" />
                    </span>
                  )}
                </button>
                {item.imageUrl && (
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => props.onRemoveItemImage(item)}
                    title={t('goldPrices.removeItemPicture')}
                    className="absolute -top-1.5 -end-1.5 w-5 h-5 rounded-full bg-[#0f172a] border border-[#475569] text-gray-300 hover:text-red-400 hover:border-red-400 flex items-center justify-center opacity-0 group-hover/pic:opacity-100 focus:opacity-100 transition-opacity"
                  >
                    <X size={12} />
                  </button>
                )}
              </div>
              <div className="flex-1 min-w-[10rem]">
                <p className="font-medium">{item.nameEn}</p>
                <p className="text-xs text-gray-400 flex flex-wrap gap-x-3">
                  {item.nameAr && <span dir="rtl">{item.nameAr}</span>}
                  {item.nameCkb && <span dir="rtl">{item.nameCkb}</span>}
                </p>
                {itemNote && <p dir="auto" className="text-xs text-gray-500 mt-0.5 line-clamp-1" title={itemNote}>{itemNote}</p>}
              </div>

              {item.priceMode === 'FORMULA' ? (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => props.onEditItem(item)}
                  title={t('goldPrices.editItemPricing')}
                  className="w-[13.5rem] px-3 py-1.5 bg-[#0f172a] border border-[#334155] rounded text-start hover:border-[#D4AF37] disabled:opacity-50"
                >
                  <span className="flex items-center gap-2 text-sm text-white" title={item.isLive ? undefined : t('goldPrices.notLive')}>
                    <LiveDot on={item.isLive} />
                    {item.price > 0 ? (
                      <span dir="ltr" className="font-semibold tabular-nums truncate">
                        {formatPrice(item.price)} <span className="text-xs font-normal text-gray-400">{item.currency}</span>
                      </span>
                    ) : (
                      <span className="text-xs text-gray-400 truncate">{t('goldPrices.noPriceYet')}</span>
                    )}
                  </span>
                  <span className="flex items-center gap-1.5 mt-0.5 text-xs text-gray-400">
                    <span className="text-[#D4AF37] shrink-0">{item.pair && t(`priceFormula.metals.${item.pair}`)}</span>
                    <span dir="ltr" className="font-mono truncate">{item.formula}</span>
                  </span>
                </button>
              ) : (
              <div className="flex items-center gap-2">
                <input
                  type="number"
                  min="0"
                  step="0.01"
                  value={value}
                  onChange={(e) => props.onDraft(item.id, e.target.value)}
                  dir="ltr"
                  aria-label={t('goldPrices.price')}
                  className={`w-40 px-3 py-2 bg-[#0f172a] border rounded text-sm text-white focus:outline-none ${
                    invalid
                      ? 'border-red-500'
                      : changed
                        ? 'border-[#D4AF37] bg-[#D4AF37]/10'
                        : 'border-[#334155] focus:border-[#D4AF37]'
                  }`}
                />
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => props.onEditItem(item)}
                  title={t('goldPrices.changeCurrency')}
                  className="text-xs text-gray-400 w-12 truncate text-start hover:text-[#D4AF37] disabled:opacity-50"
                >
                  {item.currency}
                </button>
              </div>
              )}

              <div className="flex items-center gap-1">
                <button
                  className={`${iconBtn} me-1 ${item.priceMode === 'FORMULA' ? 'invisible' : ''}`}
                  disabled={busy}
                  onClick={() => props.onEditItem(item, 'FORMULA')}
                  title={t('goldPrices.makeLive')}
                >
                  <Activity size={16} />
                </button>
                <Toggle
                  checked={item.isActive}
                  disabled={busy}
                  onChange={() => props.onToggleItem(item)}
                  title={item.isActive ? t('goldPrices.hideItem') : t('goldPrices.showItem')}
                />
                <button className={`${iconBtn} ms-2`} disabled={busy || i === 0} onClick={() => props.onMoveItem(i, -1)} title={t('goldPrices.moveUp')}>
                  <ChevronUp size={16} />
                </button>
                <button className={iconBtn} disabled={busy || i === group.items.length - 1} onClick={() => props.onMoveItem(i, 1)} title={t('goldPrices.moveDown')}>
                  <ChevronDown size={16} />
                </button>
                {otherGroups.length > 0 && (
                  <select
                    value=""
                    disabled={busy}
                    onChange={(e) => e.target.value && props.onItemToGroup(item, e.target.value)}
                    className="ms-1 max-w-[9rem] px-2 py-1.5 bg-[#0f172a] border border-[#334155] rounded text-xs text-gray-300 disabled:opacity-50"
                    title={t('goldPrices.moveToGroup')}
                  >
                    <option value="">{t('goldPrices.moveToGroup')}</option>
                    {otherGroups.map((g) => (
                      <option key={g.id} value={g.id}>{g.nameEn}</option>
                    ))}
                  </select>
                )}
                <button className={`${iconBtn} text-[#D4AF37]`} disabled={busy} onClick={() => props.onEditItem(item)} title={t('goldPrices.editItem')}>
                  <Pencil size={15} />
                </button>
                <button className={`${iconBtn} text-red-400 hover:text-red-300`} disabled={busy} onClick={() => props.onDeleteItem(item)} title={t('goldPrices.deleteItem')}>
                  <Trash2 size={15} />
                </button>
              </div>
            </div>
          );
        })}
      </div>

      {/* Add a price */}
      <form onSubmit={addItem} className="px-5 py-4 border-t border-[#334155] bg-[#0f172a]/40 rounded-b-xl">
        <p className="text-xs text-gray-400 mb-2">{t('goldPrices.addItemTitle')}</p>
        <div className="grid grid-cols-2 sm:grid-cols-3 gap-2 items-start">
          <input
            value={newItem.nameEn}
            onChange={(e) => setNewItem({ ...newItem, nameEn: e.target.value })}
            maxLength={100}
            dir="ltr"
            placeholder={`${t('goldPrices.nameEn')} *`}
            className={smallInput}
          />
          <input
            value={newItem.nameAr}
            onChange={(e) => setNewItem({ ...newItem, nameAr: e.target.value })}
            maxLength={100}
            dir="rtl"
            placeholder={t('goldPrices.nameAr')}
            className={smallInput}
          />
          <input
            value={newItem.nameCkb}
            onChange={(e) => setNewItem({ ...newItem, nameCkb: e.target.value })}
            maxLength={100}
            dir="rtl"
            placeholder={t('goldPrices.nameCkb')}
            className={smallInput}
          />
        </div>
        <div className="flex flex-wrap items-end justify-between gap-3 mt-3">
          <div className="flex-1 min-w-[16rem]">
            <PricingFields value={pricing} onChange={setPricing} quotes={quotes} />
          </div>
          <button
            type="submit"
            disabled={busy || adding}
            className="flex items-center justify-center gap-1 px-4 py-2 bg-[#D4AF37]/15 text-[#D4AF37] border border-[#D4AF37]/40 rounded text-sm font-semibold hover:bg-[#D4AF37]/25 disabled:opacity-50"
          >
            <Plus size={16} /> {t('goldPrices.addItem')}
          </button>
        </div>
        <div className="mt-3">
          {note ? (
            <NoteFields value={note} onChange={setNote} />
          ) : (
            <button type="button" onClick={() => setNote(emptyNote)} className="flex items-center gap-1 text-xs text-gray-400 hover:text-[#D4AF37]">
              <Plus size={14} /> {t('goldPrices.addNote')}
            </button>
          )}
        </div>
        {addError && <p className="text-red-400 text-xs mt-2">{addError}</p>}
      </form>
    </div>
  );
}
