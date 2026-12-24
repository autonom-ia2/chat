// #4148 — a pergunta "esta conversa pode ter a faixa do seguro?" e o endereço da
// peça, que só é baixada quando a resposta é sim (como em segurosNoPainel.js).
// Resolver muda o seguro e a ficha: é de quem pode editar a pessoa.
import { computed, defineAsyncComponent } from 'vue';
import { useRelationshipPermissions } from 'dashboard/composables/useRelationshipPermissions';
import { useContaDeSeguros } from './useContaDeSeguros';

const SeguroComAEquipe = defineAsyncComponent(
  () => import('../components/carteira/equipe/SeguroComAEquipe.vue')
);

export const useFaixaDoSeguroNaConversa = () => {
  const contaDeSeguros = useContaDeSeguros();
  const { canManageRelationshipRecords } = useRelationshipPermissions();
  const comFaixaDoSeguro = computed(
    () => contaDeSeguros.value && canManageRelationshipRecords.value
  );

  return { SeguroComAEquipe, comFaixaDoSeguro };
};
