import React, { useEffect } from 'react';
import { PanelLeftOpen, PanelRightOpen } from 'lucide-react';
import { TopBar } from './components/TopBar';
import { LeftSidebar } from './components/LeftSidebar';
import { RightInspector } from './components/RightInspector';
import { CanvasViewport } from './canvas/CanvasViewport';
import { PhotoSelectionBar } from './components/PhotoSelectionBar';
import { PhotoLightboxModal } from './components/PhotoLightboxModal';
import { ExportModal } from './components/ExportModal';
import { MomentsPreviewModal } from './components/MomentsPreviewModal';
import { WelcomeOverlay } from './components/WelcomeOverlay';
import { useStudioStore } from './store/useStudioStore';

export const App: React.FC = () => {
  const initHealth = useStudioStore((s) => s.initHealth);
  const photoCount = useStudioStore((s) => s.photos.length);
  const leftOpen = useStudioStore((s) => s.leftOpen);
  const rightOpen = useStudioStore((s) => s.rightOpen);
  const toggleLeftPanel = useStudioStore((s) => s.toggleLeftPanel);
  const toggleRightPanel = useStudioStore((s) => s.toggleRightPanel);
  const toastMessage = useStudioStore((s) => s.toastMessage);

  useEffect(() => {
    initHealth();
  }, [initHealth]);

  return (
    <div className="w-screen h-screen flex flex-col overflow-hidden" style={{ background: 'var(--washi-canvas)' }}>
      <TopBar />
      <div className="flex-1 flex min-h-0 overflow-hidden relative">
        {leftOpen && <LeftSidebar />}
        <main className="flex-1 relative min-w-0 h-full overflow-hidden flex">
          <CanvasViewport />
          <PhotoSelectionBar />

          {/* Slim expand handles when sidebars are collapsed */}
          {!leftOpen && (
            <button
              onClick={toggleLeftPanel}
              title="展开左侧面板"
              className="y-btn absolute left-2.5 top-3 z-20 w-8 h-8 p-0 rounded-lg"
              style={{
                background: 'rgba(252,251,248,0.92)',
                border: '1px solid var(--hairline-strong)',
                boxShadow: '0 4px 16px rgba(43,40,37,0.10)',
                backdropFilter: 'blur(8px)',
                color: 'var(--ink-primary)',
              }}
            >
              <PanelLeftOpen className="w-4 h-4" />
            </button>
          )}
          {!rightOpen && (
            <button
              onClick={toggleRightPanel}
              title="展开右侧参数面板"
              className="y-btn absolute right-2.5 top-3 z-20 w-8 h-8 p-0 rounded-lg"
              style={{
                background: 'rgba(252,251,248,0.92)',
                border: '1px solid var(--hairline-strong)',
                boxShadow: '0 4px 16px rgba(43,40,37,0.10)',
                backdropFilter: 'blur(8px)',
                color: 'var(--ink-primary)',
              }}
            >
              <PanelRightOpen className="w-4 h-4" />
            </button>
          )}

          {/* Global floating toast — anchored above bottom HUD so it never collides with PhotoSelectionBar */}
          {toastMessage && (
            <div
              className="y-toast pointer-events-none absolute bottom-16 left-1/2 z-40 px-3.5 py-1.5 rounded-full text-[11.5px] font-medium whitespace-nowrap"
              style={{
                background: 'rgba(43,40,37,0.88)',
                color: '#FAF8F3',
                boxShadow: '0 8px 24px rgba(28,24,20,0.22)',
                backdropFilter: 'blur(8px)',
              }}
            >
              {toastMessage}
            </div>
          )}
        </main>
        {rightOpen && <RightInspector />}
      </div>
      {photoCount === 0 && <WelcomeOverlay />}
      <PhotoLightboxModal />
      <MomentsPreviewModal />
      <ExportModal />
    </div>
  );
};

export default App;
