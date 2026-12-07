import { useTranslation } from 'react-i18next';
import { STATUS_STYLES, type WalletStatus } from '../../lib/wallet';

export default function WalletStatusPill({ status }: { status: WalletStatus }) {
  const { t } = useTranslation();
  return (
    <span className={`inline-block px-2 py-1 rounded text-xs font-semibold whitespace-nowrap ${STATUS_STYLES[status]}`}>
      {t(`wallet.status.${status}`)}
    </span>
  );
}
