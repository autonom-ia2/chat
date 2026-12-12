<script setup>
import { computed, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useAlertasDaConexao } from './useAlertasDaConexao';
import { quando } from './quando';

// #3703 PR 4 — seguradora que não aceita o acesso da corretora: quem, onde arrumar, e que o agente segue cotando com
// as outras. Substitui o cartão "Seguradoras com credencial pendente" da aba antiga, com a mesma informação (quantas,
// quais, quando foi vista, onde se corrige, que o cliente não fica sabendo). Sem botão próprio (decisão 5): o aviso
// não impede a seguradora de ser tentada, e a próxima cotação em que ela aceitar o apaga.
const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA';
const canManage = useCanManage('insurance_manage');
const id = `recusa-${useId()}`;

const { agente } = useConexaoDaCotacao();
const { recusadas, cotaDeFato } = useAlertasDaConexao();

const nome = computed(
  () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
);
const emLista = nomes =>
  nomes.length < 2
    ? nomes.join('')
    : t('INSURANCE.CONEXAO_NOVA.PRODUTOS.LISTA', {
        primeiros: nomes.slice(0, -1).join(', '),
        ultimo: nomes[nomes.length - 1],
      });

// Os nomes quando se sabe todos; senão, a contagem. Lista parcial (registro antigo) não aparece: pareceria inteira.
const recusa = computed(() => {
  const r = recusadas.value;
  if (!r) return null;
  const todos = r.nomes.length === r.n;
  return {
    titulo:
      todos && r.n === 1
        ? t(`${NS}.TITULO_UMA`, { seguradora: r.nomes[0] })
        : t(`${NS}.TITULO`, { n: r.n }, r.n),
    nomes: todos && r.n > 1 ? emLista(r.nomes) : '',
    vista: r.em ? quando(t, r.em) : '',
  };
});
</script>

<template>
  <section
    v-if="recusa"
    data-recusa
    :aria-labelledby="id"
    class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-amber-3 text-n-amber-11"
    >
      <span class="i-lucide-key-round size-5" />
    </span>
    <div class="flex flex-col gap-2 min-w-0">
      <h2 :id="id" class="m-0 text-base font-semibold text-n-slate-12">
        {{ recusa.titulo }}
      </h2>
      <p
        v-if="recusa.nomes"
        data-recusa-nomes
        class="m-0 text-sm font-medium text-n-slate-12"
      >
        {{ recusa.nomes }}
      </p>
      <p class="m-0 text-sm text-n-slate-12">
        {{
          cotaDeFato
            ? t(`${NS}.SEGUE_COTANDO`, { agente: nome })
            : t(`${NS}.SEGUE`)
        }}
      </p>
      <p class="m-0 text-sm text-n-slate-12">
        {{ canManage ? t(`${NS}.ARRUMAR`) : t(`${NS}.ARRUMAR_SO_VE`) }}
      </p>
      <p v-if="recusa.vista" class="m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.VISTA`, { quando: recusa.vista }) }}
      </p>
    </div>
  </section>
</template>
