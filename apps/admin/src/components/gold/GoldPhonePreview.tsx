import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Clock, Gem, Grid2x2, Grid3x3, Heart } from 'lucide-react';
import api from '../../lib/api';
import {
  GOLD_LANGS, formatPrice, karatOf, nameIn, noteIn, visibleGroups,
  type GoldAdminView, type GoldGroup, type GoldItem, type GoldLang,
} from '../../lib/gold';
import LiveDot from '../price/LiveDot';

const LANG_LABELS: Record<GoldLang, string> = { en: 'EN', ar: 'AR', ckb: 'KU' };

/** What a card shows when the price has no picture: a coin for pieces, a bar for weights. */
function GoldArt({ group }: { group: GoldGroup }) {
  const karat = karatOf(group.nameEn);
  return (
    <div className="absolute inset-0 flex items-center justify-center bg-[radial-gradient(circle_at_50%_55%,#4a3b12,#12151d_72%)]">
      {group.unit === 'PIECE' ? (
        <div className="w-12 h-12 rounded-full bg-gradient-to-br from-[#f7df8f] via-[#D4AF37] to-[#7a5f1a] border-2 border-[#f8e7a6]/60 shadow-lg flex items-center justify-center">
          <Gem size={20} className="text-[#3b2f0b]/70" />
        </div>
      ) : (
        <div
          className="w-16 h-8 bg-gradient-to-b from-[#f7df8f] via-[#D4AF37] to-[#8a6d1f] shadow-lg flex items-center justify-center"
          style={{ clipPath: 'polygon(14% 0, 86% 0, 100% 100%, 0 100%)' }}
        >
          <span className="text-[10px] font-black text-[#3b2f0b]/80 tracking-wide">{karat ?? ''}</span>
        </div>
      )}
    </div>
  );
}

/** The picture on top, melting into the card, with the names, the price and the text under it. */
function Card({ item, group, lang, dense, showGroup }: {
  item: GoldItem; group: GoldGroup; lang: GoldLang; dense: boolean; showGroup: boolean;
}) {
  const note = noteIn(item, lang);
  const price = formatPrice(item.price);
  // A long price gets smaller, as in the app, so its decimals are never cut off.
  const priceSize = Math.min(dense ? 10 : 13, (dense ? 100 : 160) / (price.length + (item.isLive ? 2 : 0)));
  return (
    <div className={`${dense ? 'rounded-lg' : 'rounded-xl'} border border-[#334155] bg-[#12151d] overflow-hidden`}>
      <div className="relative aspect-[1/1.18]">
        {item.imageUrl ? (
          <img src={item.imageUrl} alt="" className="absolute inset-0 w-full h-full object-cover" />
        ) : (
          <GoldArt group={group} />
        )}
        <div className="absolute inset-0 bg-[linear-gradient(to_bottom,transparent_68%,#12151d_100%)]" />
        <span className="absolute top-1 end-1 w-5 h-5 rounded-full bg-black/45 flex items-center justify-center">
          <Heart size={10} className="text-white" />
        </span>
      </div>
      <div className={dense ? 'px-1.5 pb-1.5' : 'px-2 pb-2'}>
        {showGroup && <p className={`${dense ? 'text-[7.5px]' : 'text-[8.5px]'} font-semibold text-white/60 truncate`}>{nameIn(group, lang)}</p>}
        <p className={`${dense ? 'text-[9px]' : 'text-[11px]'} font-bold text-white leading-tight line-clamp-2`}>{nameIn(item, lang)}</p>
        <p dir="ltr" style={{ fontSize: priceSize }} className={`mt-0.5 font-extrabold text-[#F2CF5B] tabular-nums whitespace-nowrap ${lang === 'en' ? 'text-left' : 'text-right'}`}>
          {item.isLive && <LiveDot className="me-1" />}
          {price}
        </p>
        <p className="text-[8px] font-semibold text-white/70">{item.currency}</p>
        {note && <p dir="auto" className="mt-0.5 text-[7.5px] leading-tight text-white/70 line-clamp-2">{note}</p>}
      </div>
    </div>
  );
}

interface Slide {
  imageUrl: string;
  title?: string | null;
}

/**
 * Roughly how the app shows its Home page: the slideshow, a bar of group tabs, then the
 * products of all groups in one grid, three or two in a row. Built from divs so the panel's RTL table and
 * input rules do not leak into it.
 */
export default function GoldPhonePreview({ data }: { data: GoldAdminView }) {
  const { t, i18n } = useTranslation();
  const [lang, setLang] = useState<GoldLang>(() =>
    (GOLD_LANGS as readonly string[]).includes(i18n.language) ? (i18n.language as GoldLang) : 'en',
  );
  const [tab, setTab] = useState<string | null>(null);
  const [columns, setColumns] = useState<2 | 3>(3);
  const [slides, setSlides] = useState<Slide[]>([]);
  useEffect(() => {
    // Without the slides the preview shows the page picture; the products matter more here.
    api.get<Slide[]>('/slideshow').then(({ data: active }) => setSlides(active)).catch(() => {});
  }, []);
  // As in the app: a slide without its picture is left out, and without slides the page picture shows.
  const [missing, setMissing] = useState<string[]>([]);
  const present = slides.filter((s) => !missing.includes(s.imageUrl));
  const banner: Slide | null = present[0]
    ?? (data.imageUrl && !missing.includes(data.imageUrl) ? { imageUrl: data.imageUrl } : null);
  const tl = i18n.getFixedT(lang);
  const groups = visibleGroups(data.groups);
  // A tab whose group was hidden or deleted falls back to "All".
  const selected = groups.find((g) => g.id === tab) ?? null;
  // Groups of the same name share a tab, and a single name needs none.
  const tabs = groups.filter((g, i) => groups.findIndex((o) => nameIn(o, lang) === nameIn(g, lang)) === i);
  const selectedName = selected && tabs.length > 1 ? nameIn(selected, lang) : null;
  const products = groups
    .filter((g) => selectedName === null || nameIn(g, lang) === selectedName)
    .flatMap((group) => group.items.map((item) => ({ group, item })));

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
        {/* The first slide, or the page picture */}
        {banner && (
          <div className="relative aspect-video mx-2 mt-2 rounded-2xl overflow-hidden bg-[#1e293b]">
            <img
              key={banner.imageUrl}
              src={banner.imageUrl}
              alt=""
              onError={() => setMissing((urls) => [...urls, banner.imageUrl])}
              className="absolute inset-0 w-full h-full object-cover"
            />
            {banner.title && (
              <p dir="auto" className="absolute inset-x-0 bottom-0 px-3 pt-6 pb-2.5 bg-gradient-to-t from-black/80 to-transparent text-white font-bold text-xs truncate">
                {banner.title}
              </p>
            )}
            {present.length > 1 && (
              <div className="absolute bottom-2 end-3 flex gap-1">
                {present.map((_, i) => (
                  <span key={i} className={`h-1 rounded-full ${i === 0 ? 'w-3 bg-[#D4AF37]' : 'w-1 bg-white/75'}`} />
                ))}
              </div>
            )}
          </div>
        )}

        {/* The title, how fresh the prices are, and the choice of columns */}
        <div className="flex items-center justify-between gap-2 px-3 pt-3">
          <div className="min-w-0">
            <p className="text-sm font-extrabold text-white">{tl('goldPrices.previewTitle')}</p>
            {data.updatedAt && (
              <p className="flex items-center gap-1 text-[9px] font-semibold text-gray-400">
                <Clock size={9} /><span dir="ltr">{new Date(data.updatedAt).toLocaleDateString('en-CA')}</span>
              </p>
            )}
          </div>
          <div className="flex p-0.5 rounded-lg border border-[#334155] bg-[#111a2e]">
            {([[3, Grid3x3], [2, Grid2x2]] as const).map(([count, Icon]) => (
              <button
                key={count}
                onClick={() => setColumns(count)}
                aria-pressed={columns === count}
                title={t('goldPrices.columns', { count })}
                className={`px-2 py-1 rounded-md ${columns === count ? 'bg-[#D4AF37]/20 text-[#D4AF37]' : 'text-gray-500 hover:text-white'}`}
              >
                <Icon size={13} />
              </button>
            ))}
          </div>
        </div>

        {/* Group tabs */}
        {groups.length > 0 && (
          <div className="flex gap-1.5 px-3 py-2.5 overflow-x-auto [scrollbar-width:none] border-b border-[#334155]/60">
            <button className={chip(selectedName === null)} onClick={() => setTab(null)}>{tl('goldPrices.previewAll')}</button>
            {tabs.length > 1 && tabs.map((g) => (
              <button key={g.id} className={chip(selectedName === nameIn(g, lang))} onClick={() => setTab(g.id)}>
                {nameIn(g, lang)}
              </button>
            ))}
          </div>
        )}

        {/* Product cards */}
        <div className="p-3 max-h-[440px] overflow-y-auto [scrollbar-width:thin] [scrollbar-color:#334155_transparent]">
          {groups.length === 0 && (
            <p className="text-center text-xs text-gray-500 py-8">{tl('goldPrices.previewEmpty')}</p>
          )}
          <div className={`grid ${columns === 3 ? 'grid-cols-3 gap-1.5' : 'grid-cols-2 gap-2'}`}>
            {products.map(({ group, item }) => (
              <Card key={item.id} item={item} group={group} lang={lang} dense={columns === 3} showGroup={selectedName === null} />
            ))}
          </div>
        </div>
      </div>
      <p className="text-xs text-gray-500 mt-3 text-center">{t('goldPrices.previewNote')}</p>
    </div>
  );
}
