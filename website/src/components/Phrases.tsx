/** 中文大标题按标点断句，换行只发生在句读处 */
export function Phrases({ text }: { text: string }) {
  const parts = text.match(/[^：，。？！；]+[：，。？！；]*/g);
  if (!parts || parts.length < 2) return <>{text}</>;
  return (
    <>
      {parts.map((part, i) => (
        <span key={i} className="inline-block [text-wrap:balance]">
          {part}
        </span>
      ))}
    </>
  );
}
