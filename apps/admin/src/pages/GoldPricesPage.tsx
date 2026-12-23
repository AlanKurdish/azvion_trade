import { useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Coins, ImageIcon, Plus, Save, Trash2, Upload } from 'lucide-react';
import api from '../lib/api';
import { apiErrorMessage } from '../lib/apiError';
import {
  IMAGE_MAX_BYTES, IMAGE_TYPES, knownCurrency, moveId, parsePrice, pricingBody, withLivePrices,
  type GoldAdminView, type GoldGroup, type GoldItem, type PriceMode, type PricingDraft,
} from '../lib/gold';
import { useLiveQuotes } from '../lib/liveQuotes';
import GoldGroupCard, { type NewItemValues } from '../components/gold/GoldGroupCard';
import GoldNamesModal, { type GoldNamesValues } from '../components/gold/GoldNamesModal';
import GoldPhonePreview from '../components/gold/GoldPhonePreview';

type ModalState =
  | { kind: 'group'; group: GoldGroup | null }
  | { kind: 'item'; item: GoldItem; pricing: PricingDraft };

type WriteResponse = Promise<{ data: GoldAdminView }>;

/** The items whose price is typed; the others follow a formula. */
const fixedItems = (view: GoldAdminView) => view.groups.flatMap((g) => g.items).filter((i) => i.priceMode === 'FIXED');

/** Keeps only drafts for fixed prices that still exist and still differ from what is saved. */
function pruneDrafts(drafts: Record<string, string>, view: GoldAdminView): Record<string, string> {
  const saved = new Map(fixedItems(view).map((i) => [i.id, i.price]));
  const next: Record<string, string> = {};
  for (const [id, value] of Object.entries(drafts)) {
    if (saved.has(id) && parsePrice(value) !== saved.get(id)) next[id] = value;
  }
  return next;
}

export default function GoldPricesPage() {
  const { t } = useTranslation();
  const [data, setData] = useState<GoldAdminView | null>(null);
  /** null = no error; '' = failed without a server message. */
  const [loadError, setLoadError] = useState<string | null>(null);
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [currencyDraft, setCurrencyDraft] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [savedMsg, setSavedMsg] = useState('');
  const [modal, setModal] = useState<ModalState | null>(null);
  const [dragOver, setDragOver] = useState(false);
  const [uploading, setUploading] = useState(false);
  const fileRef = useRef<HTMLInputElement>(null);
  // One hidden file input for every price's picture; it remembers which price asked.
  const itemFileRef = useRef<HTMLInputElement>(null);
  const pickingItem = useRef<GoldItem | null>(null);
  const [uploadingItemId, setUploadingItemId] = useState<string | null>(null);
  const quotes = useLiveQuotes();

  useEffect(() => {
    api.get<GoldAdminView>('/gold-prices/admin')
      .then(({ data: view }) => setData(view))
      .catch((err) => setLoadError(apiErrorMessage(err, '')));
    // Load once; after that every write returns the whole view.
  }, []);

  /** Every write returns the whole admin view; one write at a time so an older answer never replaces a newer one. */
  const write = async (request: () => WriteResponse): Promise<string | null> => {
    setBusy(true);
    try {
      const { data: view } = await request();
      setData(view);
      setDrafts((prev) => pruneDrafts(prev, view));
      return null;
    } catch (err) {
      return apiErrorMessage(err, t('goldPrices.saveFailed'));
    } finally {
      setBusy(false);
    }
  };

  /** A write whose error shows in the page banner. */
  const act = async (request: () => WriteResponse, okMessage = ''): Promise<boolean> => {
    setError('');
    setSavedMsg('');
    const err = await write(request);
    if (err) setError(err);
    else if (okMessage) {
      setSavedMsg(okMessage);
      setTimeout(() => setSavedMsg(''), 2500);
    }
    return !err;
  };

  // Changed prices, for the one "Save prices" button
  const changed = (data ? fixedItems(data) : []).filter((i) => drafts[i.id] !== undefined && parsePrice(drafts[i.id]) !== i.price);
  const invalidCount = changed.filter((i) => parsePrice(drafts[i.id]) === null).length;

  // Warn before closing the tab with unsaved prices
  const hasChanges = changed.length > 0;
  useEffect(() => {
    if (!hasChanges) return;
    const onBeforeUnload = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener('beforeunload', onBeforeUnload);
    return () => window.removeEventListener('beforeunload', onBeforeUnload);
  }, [hasChanges]);

  const savePrices = () => {
    if (invalidCount > 0) {
      setError(t('goldPrices.fixInvalid', { count: invalidCount }));
      return;
    }
    const prices = changed.map((i) => ({ id: i.id, price: parsePrice(drafts[i.id]) as number }));
    act(() => api.put('/gold-prices/prices', { prices }), t('goldPrices.pricesSaved', { count: prices.length }));
  };

  // ── Picture and currency ──

  const uploadImage = async (file: File) => {
    if (!IMAGE_TYPES.includes(file.type)) return setError(t('goldPrices.imageType'));
    if (file.size > IMAGE_MAX_BYTES) return setError(t('goldPrices.imageTooLarge'));
    setUploading(true);
    // Upload first, then make it the page's picture
    await act(async () => api.put('/gold-prices/page', { imageUrl: await uploadFile(file) }));
    setUploading(false);
  };

  /** Uploads a picture and returns its URL, or throws. */
  const uploadFile = async (file: File) => {
    const form = new FormData();
    form.append('image', file);
    const { data: up } = await api.post<{ url: string }>('/gold-prices/image', form, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
    return up.url;
  };

  const pickItemImage = (item: GoldItem) => {
    pickingItem.current = item;
    itemFileRef.current?.click();
  };

  const uploadItemImage = async (item: GoldItem, file: File) => {
    if (!IMAGE_TYPES.includes(file.type)) return setError(t('goldPrices.imageType'));
    if (file.size > IMAGE_MAX_BYTES) return setError(t('goldPrices.imageTooLarge'));
    setUploadingItemId(item.id);
    await act(async () => {
      const imageUrl = await uploadFile(file);
      return api.patch(`/gold-prices/items/${item.id}`, { imageUrl });
    });
    setUploadingItemId(null);
  };

  const removeItemImage = (item: GoldItem) => {
    if (!confirm(t('goldPrices.confirmRemoveItemPicture', { name: item.nameEn }))) return;
    act(() => api.patch(`/gold-prices/items/${item.id}`, { imageUrl: '' }));
  };

  const removeImage = () => {
    if (!confirm(t('goldPrices.confirmRemoveImage'))) return;
    act(() => api.put('/gold-prices/page', { imageUrl: '' }));
  };

  const saveCurrency = async () => {
    if (currencyDraft === null) return;
    const ok = await act(() => api.put('/gold-prices/page', { currency: currencyDraft.trim() }), t('goldPrices.currencySaved'));
    if (ok) setCurrencyDraft(null);
  };

  // ── Groups ──

  const moveGroup = (index: number, dir: -1 | 1) => {
    if (!data) return;
    const ids = moveId(data.groups.map((g) => g.id), index, dir);
    act(() => api.put('/gold-prices/groups/order', { ids }));
  };

  const deleteGroup = (g: GoldGroup) => {
    if (!confirm(t('goldPrices.confirmDeleteGroup', { name: g.nameEn, count: g.items.length }))) return;
    act(() => api.delete(`/gold-prices/groups/${g.id}`));
  };

  const saveGroup = (group: GoldGroup | null, v: GoldNamesValues) => {
    const body = { nameEn: v.nameEn, nameAr: v.nameAr, nameCkb: v.nameCkb, unit: v.unit, isActive: v.isActive };
    return write(() => (group ? api.patch(`/gold-prices/groups/${group.id}`, body) : api.post('/gold-prices/groups', body)));
  };

  // ── Prices ──

  const moveItem = (group: GoldGroup, index: number, dir: -1 | 1) => {
    const ids = moveId(group.items.map((i) => i.id), index, dir);
    act(() => api.put(`/gold-prices/groups/${group.id}/items/order`, { ids }));
  };

  const deleteItem = (item: GoldItem) => {
    if (!confirm(t('goldPrices.confirmDeleteItem', { name: item.nameEn }))) return;
    act(() => api.delete(`/gold-prices/items/${item.id}`));
  };

  const addItem = (group: GoldGroup, v: NewItemValues) =>
    write(() => api.post(`/gold-prices/groups/${group.id}/items`, {
      nameEn: v.nameEn, nameAr: v.nameAr, nameCkb: v.nameCkb, ...v.pricing, currency: v.currency, ...v.note, isActive: true,
    }));

  const editItem = (item: GoldItem, mode: PriceMode = item.priceMode) =>
    setModal({
      kind: 'item',
      item,
      pricing: {
        mode,
        // A price typed in the list and not saved yet goes along.
        price: item.priceMode === 'FIXED' ? (drafts[item.id] ?? String(item.price)) : '',
        pair: item.pair ?? 'XAUUSD',
        formula: item.formula ?? '',
        currency: knownCurrency(item.currency),
      },
    });

  const saveItem = async (item: GoldItem, v: GoldNamesValues) => {
    const priced = v.pricing && pricingBody(v.pricing);
    const body = priced && 'body' in priced ? priced.body : null;
    const same = body?.priceMode === item.priceMode && (body.priceMode === 'FIXED'
      ? body.price === item.price
      : body.pair === item.pair && body.formula === item.formula);
    // Sent only when it was changed: other edits leave a product without its own currency as it is.
    const currency = v.pricing?.currency ?? null;
    const newCurrency = currency && currency !== knownCurrency(item.currency) ? { currency } : null;
    const err = await write(() => api.patch(`/gold-prices/items/${item.id}`, {
      nameEn: v.nameEn, nameAr: v.nameAr, nameCkb: v.nameCkb, ...v.note, isActive: v.isActive, ...(same ? null : body), ...newCurrency,
    }));
    // The price in the editor replaces the one typed in the list.
    if (!err) setDrafts((prev) => Object.fromEntries(Object.entries(prev).filter(([id]) => id !== item.id)));
    return err;
  };

  if (!data) {
    return (
      <div className="flex items-center justify-center h-64">
        {loadError !== null ? (
          <p className="text-red-400">{loadError || t('goldPrices.loadFailed')}</p>
        ) : (
          <div className="w-8 h-8 border-2 border-[#D4AF37] border-t-transparent rounded-full animate-spin" />
        )}
      </div>
    );
  }

  const live = withLivePrices(data, quotes);
  const currencyValue = currencyDraft ?? data.currency;
  const currencyDirty = currencyDraft !== null && currencyDraft.trim() !== data.currency;

  return (
    <div>
      <div className="flex flex-wrap items-start justify-between gap-4 mb-6">
        <div>
          <h2 className="text-2xl font-bold flex items-center gap-2">
            <Coins className="text-[#D4AF37]" size={26} /> {t('goldPrices.title')}
          </h2>
          <p className="text-sm text-gray-400 mt-1">{t('goldPrices.subtitle')}</p>
          <p className="text-xs text-gray-500 mt-1">
            {data.updatedAt
              ? t('goldPrices.lastUpdated', { date: new Date(data.updatedAt).toLocaleString() })
              : t('goldPrices.neverUpdated')}
          </p>
        </div>
        <div className="flex items-center gap-2">
          <button
            onClick={() => setModal({ kind: 'group', group: null })}
            disabled={busy}
            className="flex items-center gap-2 px-4 py-2 bg-[#1e293b] border border-[#334155] rounded-lg text-gray-200 hover:text-white disabled:opacity-50"
          >
            <Plus size={18} /> {t('goldPrices.addGroup')}
          </button>
        </div>
      </div>

      {error && (
        <div className="mb-4 p-3 bg-red-500/20 border border-red-500/30 rounded-lg text-red-400 text-sm">{error}</div>
      )}
      {savedMsg && !error && (
        <div className="mb-4 p-3 bg-green-500/10 border border-green-500/30 rounded-lg text-green-400 text-sm">{savedMsg}</div>
      )}

      <div className="grid grid-cols-1 xl:grid-cols-[minmax(0,1fr)_320px] gap-6 items-start">
        <div className="space-y-6 min-w-0">
          {/* Picture + currency */}
          <div className="bg-[#1e293b] rounded-xl border border-[#334155] p-5">
            <h3 className="font-semibold mb-3">{t('goldPrices.pictureTitle')}</h3>
            <div className="flex flex-col md:flex-row gap-5">
              <div className="md:w-80 shrink-0">
                <input
                  ref={fileRef}
                  type="file"
                  accept={IMAGE_TYPES.join(',')}
                  className="hidden"
                  onChange={(e) => {
                    const file = e.target.files?.[0];
                    if (file) uploadImage(file);
                    e.target.value = '';
                  }}
                />
                <div
                  className={`relative h-44 rounded-lg border-2 border-dashed overflow-hidden transition-colors ${
                    dragOver ? 'border-[#D4AF37] bg-[#D4AF37]/10' : 'border-[#334155]'
                  }`}
                  onDragOver={(e) => { e.preventDefault(); setDragOver(true); }}
                  onDragLeave={() => setDragOver(false)}
                  onDrop={(e) => {
                    e.preventDefault();
                    setDragOver(false);
                    const file = e.dataTransfer.files?.[0];
                    if (file && !busy) uploadImage(file);
                  }}
                >
                  {data.imageUrl ? (
                    <img src={data.imageUrl} alt={t('goldPrices.pictureTitle')} className="w-full h-full object-cover" />
                  ) : (
                    <div className="h-full flex flex-col items-center justify-center text-gray-500 text-sm gap-2">
                      <ImageIcon size={32} />
                      {t('goldPrices.noPicture')}
                    </div>
                  )}
                  {uploading && (
                    <div className="absolute inset-0 bg-black/50 flex items-center justify-center">
                      <div className="w-7 h-7 border-2 border-[#D4AF37] border-t-transparent rounded-full animate-spin" />
                    </div>
                  )}
                </div>
                <div className="flex gap-2 mt-3">
                  <button
                    onClick={() => fileRef.current?.click()}
                    disabled={busy}
                    className="flex-1 flex items-center justify-center gap-2 px-3 py-2 bg-[#0f172a] border border-[#334155] rounded-lg text-sm text-gray-200 hover:text-white disabled:opacity-50"
                  >
                    <Upload size={16} /> {data.imageUrl ? t('goldPrices.replacePicture') : t('goldPrices.uploadPicture')}
                  </button>
                  {data.imageUrl && (
                    <button
                      onClick={removeImage}
                      disabled={busy}
                      className="flex items-center justify-center gap-2 px-3 py-2 bg-red-500/10 border border-red-500/30 rounded-lg text-sm text-red-400 hover:bg-red-500/20 disabled:opacity-50"
                    >
                      <Trash2 size={16} /> {t('goldPrices.removePicture')}
                    </button>
                  )}
                </div>
                <p className="text-xs text-gray-500 mt-2">{t('goldPrices.pictureHint')}</p>
              </div>

              <div className="flex-1">
                <label className="block text-sm text-gray-400 mb-1">{t('goldPrices.currency')}</label>
                <div className="flex gap-2">
                  <input
                    value={currencyValue}
                    onChange={(e) => setCurrencyDraft(e.target.value)}
                    maxLength={10}
                    placeholder="IQD"
                    className="w-40 px-4 py-2.5 bg-[#0f172a] border border-[#334155] rounded-lg text-white focus:outline-none focus:border-[#D4AF37]"
                  />
                  <button
                    onClick={saveCurrency}
                    disabled={busy || !currencyDirty}
                    className="px-5 py-2.5 bg-[#D4AF37] text-black rounded-lg font-semibold hover:bg-[#c4a030] disabled:opacity-50"
                  >
                    {t('goldPrices.save')}
                  </button>
                </div>
                <p className="text-xs text-gray-500 mt-2">{t('goldPrices.currencyHelp')}</p>
              </div>
            </div>
          </div>

          {/* Groups */}
          <input
            ref={itemFileRef}
            type="file"
            accept={IMAGE_TYPES.join(',')}
            className="hidden"
            onChange={(e) => {
              const file = e.target.files?.[0];
              const item = pickingItem.current;
              e.target.value = '';
              if (file && item) uploadItemImage(item, file);
            }}
          />
          {data.groups.some((g) => g.items.length > 0) && (
            <p className="text-xs text-gray-500 flex items-center gap-1.5 mb-4">
              <ImageIcon size={14} className="shrink-0" /> {t('goldPrices.itemPictureHint')}
            </p>
          )}
          {data.groups.length === 0 ? (
            <div className="bg-[#1e293b] rounded-xl border border-[#334155] p-12 text-center text-gray-400">
              {t('goldPrices.noGroups')}
            </div>
          ) : (
            live.groups.map((g, i) => (
              <GoldGroupCard
                key={g.id}
                group={g}
                index={i}
                groupCount={data.groups.length}
                groups={data.groups}
                pageCurrency={data.currency}
                quotes={quotes}
                drafts={drafts}
                busy={busy}
                onDraft={(id, value) => setDrafts((prev) => ({ ...prev, [id]: value }))}
                onMoveGroup={(dir) => moveGroup(i, dir)}
                onEditGroup={() => setModal({ kind: 'group', group: g })}
                onToggleGroup={() => act(() => api.patch(`/gold-prices/groups/${g.id}`, { isActive: !g.isActive }))}
                onDeleteGroup={() => deleteGroup(g)}
                onMoveItem={(index, dir) => moveItem(g, index, dir)}
                onToggleItem={(item) => act(() => api.patch(`/gold-prices/items/${item.id}`, { isActive: !item.isActive }))}
                onEditItem={editItem}
                onDeleteItem={deleteItem}
                onItemToGroup={(item, groupId) => act(() => api.patch(`/gold-prices/items/${item.id}`, { groupId }))}
                onPickItemImage={pickItemImage}
                onRemoveItemImage={removeItemImage}
                uploadingItemId={uploadingItemId}
                onAddItem={(v) => addItem(g, v)}
              />
            ))
          )}

          {hasChanges && (
            <div className="sticky bottom-0 z-10 flex flex-wrap items-center justify-between gap-3 px-5 py-3 bg-[#1e293b] border border-[#D4AF37]/40 rounded-xl shadow-2xl">
              <span className="text-sm text-gray-300">
                {t('goldPrices.unsaved', { count: changed.length })}
                {invalidCount > 0 && <span className="text-red-400 ms-2">{t('goldPrices.fixInvalid', { count: invalidCount })}</span>}
              </span>
              <div className="flex gap-2">
                <button
                  onClick={() => setDrafts({})}
                  disabled={busy}
                  className="px-4 py-2 border border-[#334155] rounded-lg text-sm text-gray-300 hover:bg-white/5 disabled:opacity-50"
                >
                  {t('goldPrices.discard')}
                </button>
                <button
                  onClick={savePrices}
                  disabled={busy || invalidCount > 0}
                  className="flex items-center gap-2 px-4 py-2 bg-[#D4AF37] text-black rounded-lg text-sm font-semibold hover:bg-[#c4a030] disabled:opacity-50"
                >
                  <Save size={16} /> {t('goldPrices.savePricesCount', { count: changed.length })}
                </button>
              </div>
            </div>
          )}
        </div>

        <div className="xl:sticky xl:top-0">
          <GoldPhonePreview data={live} />
        </div>
      </div>

      {modal?.kind === 'group' && (
        <GoldNamesModal
          title={modal.group ? t('goldPrices.editGroup') : t('goldPrices.addGroup')}
          withUnit
          submitLabel={modal.group ? t('goldPrices.save') : t('goldPrices.create')}
          initial={{
            nameEn: modal.group?.nameEn ?? '',
            nameAr: modal.group?.nameAr ?? '',
            nameCkb: modal.group?.nameCkb ?? '',
            unit: modal.group?.unit ?? 'GRAM',
            isActive: modal.group?.isActive ?? true,
          }}
          onClose={() => setModal(null)}
          onSubmit={(v) => saveGroup(modal.group, v)}
        />
      )}
      {modal?.kind === 'item' && (
        <GoldNamesModal
          title={t('goldPrices.editItem')}
          withUnit={false}
          submitLabel={t('goldPrices.save')}
          initial={{
            nameEn: modal.item.nameEn,
            nameAr: modal.item.nameAr ?? '',
            nameCkb: modal.item.nameCkb ?? '',
            unit: 'GRAM',
            isActive: modal.item.isActive,
            pricing: modal.pricing,
            note: {
              noteEn: modal.item.noteEn ?? '',
              noteAr: modal.item.noteAr ?? '',
              noteCkb: modal.item.noteCkb ?? '',
            },
          }}
          live={{ quotes, saved: { price: modal.item.price, currency: modal.item.currency } }}
          onClose={() => setModal(null)}
          onSubmit={(v) => saveItem(modal.item, v)}
        />
      )}
    </div>
  );
}
