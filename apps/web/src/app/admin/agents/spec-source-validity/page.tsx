import { redirect } from 'next/navigation';
/** Keep old bookmarks within the single existing Reviews flow. */
export default function SpecSourceValidityPage() {
  redirect('/admin/agents?agent=SPEC_INTELLIGENCE');
}
