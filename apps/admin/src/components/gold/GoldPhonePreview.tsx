import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Clock, Gem } from 'lucide-react';
import {
  GOLD_LANGS, formatPrice, karatOf, nameIn, visibleGroups,
  type GoldAdminView, type GoldGroup, type GoldItem, type GoldLang,
} from '../../lib/gold';
import LiveDot from '../price/LiveDot';

const LANG_LABELS: Record<GoldLang, string> = { en: 'EN', ar: 'AR', ckb: 'KU' };

/** What a card shows when the price has no picture: a coin for pieces, a bar for weights, high in the card. */
function GoldArt({ group }: { group: GoldGroup }) {
  const karat = karatOf(group.nameEn);
  return (
    <div className="absolute inset-0 flex justify-center pt-[22%] bg-[radial-gradient(circle_at_50%_32%,#4a3b12,#0e0f12_72%)]">
      {group.unit === 'PIECE' ? (
        <div className="w-14 h-14 rounded-full bg-gradient-to-br from-[#f7df8f] via-[#D4AF37] to-[#7a5f1a] border-2 border-[#f8e7a6]/60 shadow-lg flex items-center justify-center">
          <Gem size={20} className="text-[#3b2f0b]/70" />
        </div>
      ) : (
        <div
          className="w-20 h-10 mt-2 bg-gradient-to-b from-[#f7df8f] via-[#D4AF37] to-[#8a6d1f] shadow-lg flex items-center justify-center"
          style={{ clipPath: 'polygon(14% 0, 86% 0, 100% 100%, 0 100%)' }}
        >
          <span className="text-[10px] font-black text-[#3b2f0b]/80 tracking-wide">{karat ?? ''}</span>
        </div>
      )}
    </div>
  );
}

/** The picture fills the card; the names and the price sit on a dark fade at the bottom. */
function Card({ item, group, lang, unitLabel }: {
  item: GoldItem; group: GoldGroup; lang: GoldLang; unitLabel: string;
}) {
  return (
    <div className="relative aspect-[3/4] rounded-xl border border-[#334155] bg-[#0e0f12] overflow-hidden">
      {item.imageUrl ? (
        <img src={item.imageUrl} alt="" className="absolute inset-0 w-full h-full object-cover" />
      ) : (
        <GoldArt group={group} />
      )}
      <div className="absolute inset-0 bg-[linear-gradient(to_bottom,rgba(0,0,0,0.2)_0%,transparent_38%,rgba(0,0,0,0.7)_62%,rgba(0,0,0,0.95)_100%)]" />
      <span className="absolute top-1.5 start-1.5 px-1.5 py-0.5 rounded-full bg-black/50 border border-white/15 text-[8px] font-semibold text-white/90">
        {unitLabel}
      </span>
      <div className="absolute inset-x-2 bottom-2">
        <p className="text-[8.5px] font-semibold text-[#F2CF5B]/90 truncate">{nameIn(group, lang)}</p>
        <p className="text-[11px] font-bold text-white leading-tight line-clamp-2">{nameIn(item, lang)}</p>
        <p dir="ltr" className="mt-1 tabular-nums truncate text-start">
          {item.isLive && <LiveDot className="me-1.5" />}
          <span className="text-[13px] font-extrabold text-[#F2CF5B]">{formatPrice(item.price)}</span>
          <span className="text-[8.5px] font-semibold text-white/70"> {item.currency}</span>
        </p>
      </div>
    </div>
  );
}

/**
 * Roughly how the app shows the page: the picture with the title over it, a bar
 * of group tabs, then the prices as product cards. Built from divs so the panel's
 * RTL table and input rules do not leak into it.
 */
export default function GoldPhonePreview({ data }: { data: GoldAdminView }) {
  const { t, i18n } = useTranslation();
  const [lang, setLang] = useState<GoldLang>(() =>
    (GOLD_LANGS as readonly string[]).includes(i18n.language) ? (i18n.language as GoldLang) : 'en',
  );
  const [tab, setTab] = useState<string | null>(null);
  const tl = i18n.getFixedT(lang);
  const groups = visibleGroups(data.groups);
  // A tab whose group was hidden or deleted falls back to "All".
  const selected = groups.find((g) => g.id === tab) ?? null;
  const shown = selected ? [selected] : groups;

  const chip = (active: boolean) =>
    `shrink-0 px-3 py-1 rounded-full text-[10px] font-semibold border ${
      active ? 'bg-[#D4AF37] border-[#D4AF37] text-black' : 'bg-[#111a2e] border-[#334155] text-gray-300'
    }`;

  return (
    <div>
      <div className="flex items-center justify-between mb-3">
        <p className="text-sm font-semibold text-gray-300">{t('goldPrices.preview')}</p>
        <div className="flex bg-[#0f172a] border border-[#334155] rounded-lg p-0.5">
          {GOLD_LANGS.map((l) => (
            <button
              key={l}
              onClick={() => setLang(l)}
              className={`px-2.5 py-1 rounded-md text-xs font-semibold ${lang === l ? 'bg-[#D4AF37] text-black' : 'text-gray-400 hover:text-white'}`}
            >
              {LANG_LABELS[l]}
            </button>
          ))}
        </div>
      </div>

      <div
        dir={lang === 'en' ? 'ltr' : 'rtl'}
        className="w-[280px] mx-auto rounded-[2rem] border-[6px] border-[#334155] bg-[#0b1120] overflow-hidden shadow-2xl"
      >
        {/* Picture with the page title */}
        <div className="relative h-36 bg-gradient-to-br from-[#D4AF37] to-[#6b5a1c]">
          {data.imageUrl ? (
            <img src={data.imageUrl} alt="" className="absolute inset-0 w-full h-full object-cover" />
          ) : (
            <div className="absolute inset-0 flex items-center justify-center">
              <Gem size={56} className="text-white/35" />
            </div>
          )}
          <div className="absolute inset-0 bg-gradient-to-b from-black/45 via-transparent to-black/80" />
          <p className="absolute bottom-3 start-4 text-white font-bold text-base">{tl('goldPrices.previewTitle')}</p>
          {data.updatedAt && (
            <span className="absolute bottom-3 end-3 flex items-center gap-1 px-2 py-0.5 rounded-full bg-black/45 border border-white/20 text-white/90 text-[10px] font-semibold">
              <Clock size={10} />
              <span dir="ltr">{new Date(data.updatedAt).toLocaleDateString('en-CA')}</span>
            </span>
          )}
        </div>

        {/* Group tabs */}
        {groups.length > 0 && (
          <div className="flex gap-1.5 px-3 py-2.5 overflow-x-auto [scrollbar-width:none] border-b border-[#334155]/60">
            <button className={chip(!selected)} onClick={() => setTab(null)}>{tl('goldPrices.previewAll')}</button>
            {groups.map((g) => (
              <button key={g.id} className={chip(selected?.id === g.id)} onClick={() => setTab(g.id)}>
                {nameIn(g, lang)}
              </button>
            ))}
          </div>
        )}

        {/* Product cards, by group */}
        <div className="p-3 space-y-4 max-h-[440px] overflow-y-auto [scrollbar-width:thin] [scrollbar-color:#334155_transparent]">
          {groups.length === 0 && (
            <p className="text-center text-xs text-gray-500 py-8">{tl('goldPrices.previewEmpty')}</p>
          )}
          {shown.map((g) => {
            const unitLabel = tl('goldPrices.perUnit', { unit: tl(`goldPrices.units.${g.unit}`) });
            return (
              <section key={g.id}>
                <div className="flex items-center gap-2 mb-2">
                  <span className="w-1 h-4 rounded bg-[#D4AF37] shrink-0" />
                  <span className="flex-1 text-sm font-bold text-white truncate">{nameIn(g, lang)}</span>
                  <span className="text-[10px] font-semibold text-[#D4AF37] bg-[#D4AF37]/10 rounded-full px-2 py-0.5 shrink-0">
                    {unitLabel}
                  </span>
                </div>
                <div className="grid grid-cols-2 gap-2">
                  {g.items.map((item) => (
                    <Card key={item.id} item={item} group={g} lang={lang} unitLabel={unitLabel} />
                  ))}
                </div>
              </section>
            );
          })}
        </div>
      </div>
      <p className="text-xs text-gray-500 mt-3 text-center">{t('goldPrices.previewNote')}</p>
    </div>
  );
}
