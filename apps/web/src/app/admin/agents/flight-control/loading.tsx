import { FlightStatus } from '@/components/admin/flight-control-views';
import { PageHeader } from '@/components/admin/page-header';

export default function LoadingFlightControl() {
  return (
    <>
      <PageHeader
        title="Flight Control"
        description="Operação, catálogo e configuração dos agentes."
        compact
      />
      <div className="mt-4">
        <FlightStatus>Carregando dados do Flight Control…</FlightStatus>
      </div>
    </>
  );
}
