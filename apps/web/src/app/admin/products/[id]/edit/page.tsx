import { notFound } from 'next/navigation';
import Link from 'next/link';

import { updateAdminProductAction } from './actions';

import { requireFeatureWrite23C } from '@/auth/account-tier-server';
import { AdminProductForm } from '@/components/admin/admin-product-form';
import { PageHeader } from '@/components/admin/page-header';
import { loadAdminProductForEditing } from '@/server/admin-product-service';

interface EditAdminProductPageProps {
  readonly params: Promise<{ readonly id: string }>;
}

export default async function EditAdminProductPage({ params }: EditAdminProductPageProps) {
  await requireFeatureWrite23C('vehicle-administration');
  const { id } = await params;
  const values = await loadAdminProductForEditing(id);
  if (!values) notFound();

  return (
    <>
      <PageHeader
        actions={
          <Link
            className="ui-button ui-button--secondary ui-button--action"
            href={`/admin/products/${id}/specs`}
          >
            Especificações e equipamentos
          </Link>
        }
        compact
        description="Atualize os dados principais do veículo."
        eyebrow="Catálogo"
        title="Editar veículo"
      />
      <div className="mt-5">
        <AdminProductForm
          productId={id}
          action={updateAdminProductAction.bind(null, id)}
          currentYear={new Date().getFullYear()}
          initialValues={values}
          mode="edit"
        />
      </div>
    </>
  );
}
