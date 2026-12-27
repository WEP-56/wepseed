import { useState } from 'react';
import appIcon from '@/assets/img/app-icon.webp';
import { Desk } from '@/components/Desk';
import { useTheme } from '@/lib/theme';
import { closeSheet, switchTab } from '@/state/desk';

export default function App() {
  useTheme();
  const [away, setAway] = useState(false);

  return (
    <>
      {/* 窗口收起后，桌上只剩一枚图标 */}
      <button
        type="button"
        aria-label="WEPSEED"
        tabIndex={away ? 0 : -1}
        onClick={() => setAway(false)}
        className="fixed bottom-7 left-1/2 -translate-x-1/2 transition-transform duration-300 hover:-translate-y-1"
      >
        <img src={appIcon} alt="" className="size-14 rounded-[14px]" />
      </button>
      <Desk
        away={away}
        onMinimize={() => setAway(true)}
        onClose={() => {
          setAway(true);
          window.setTimeout(() => {
            closeSheet(1);
            switchTab('new');
          }, 400);
        }}
      />
    </>
  );
}
