<script setup>
import { computed, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useAlertasDaConexao } from './useAlertasDaConexao';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { quando } from './quando';

// #3703 PR 4 — seguradora que não aceita o acesso da corretora: quem, onde arrumar, e que o agente segue cotando com
// as outras. Substitui o cartão "Seguradoras com credencial pendente" da aba antiga, com a mesma informação (quantas,
// quais, quando foi vista, onde se corrige, que o cliente não fica sabendo). No topo (`noTopo`), é o passo da tela,
// com o "Conferir agora" que deixa a lista em dia; o aviso em si só some na próxima cotação em que ela aceitar.
// `senhaAceita` (#3703 PR 2): a senha nova do Aggilizador acabou de passar. O aviso confirma isso primeiro e diz que
// falta uma coisa, para a pessoa não ler "não aceitou a senha" como se a senha nova tivesse falhado.
const props = defineProps({
  noTopo: { type: Boolean, default: false },
  senhaAceita: { type: Boolean, default: false },
});
const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA';
const canManage = useCanManage('insurance_manage');
const id = `recusa-${useId()}`;

const { conexao, agente, enviando, conferindo, conferirAgora } =
  useConexaoDaCotacao();
const { recusadas, cotaDeFato, algumaCota } = useAlertasDaConexao();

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
  const falta = props.senhaAceita ? '_FALTA' : '';
  return {
    titulo:
      todos && r.n === 1
        ? t(`${NS}.TITULO_UMA${falta}`, { seguradora: r.nomes[0] })
        : t(`${NS}.TITULO${falta}`, { n: r.n }, r.n),
    // Uma seguradora só, com nome: o passo diz qual, em vez de "cada seguradora acima".
    uma: todos && r.n === 1 ? r.nomes[0] : '',
    nomes: todos && r.n > 1 ? emLista(r.nomes) : '',
    vista: r.em ? quando(t, r.em) : '',
  };
});
// Lista relida depois da cotação que viu a recusa: o toque funcionou, e o que falta é a próxima cotação.
const conferidaDepois = computed(() => {
  const lida = conexao.value.last_capability_scan_at;
  const vista = recusadas.value?.em;
  return Boolean(lida && vista && new Date(lida) > new Date(vista));
});
// Só diz que segue com as outras quando há outras cotando; todas recusando, diz isso.
const segue = computed(() => {
  if (cotaDeFato.value) return t(`${NS}.SEGUE_COTANDO`, { agente: nome.value });
  return algumaCota.value ? t(`${NS}.SEGUE`) : t(`${NS}.SEGUE_NENHUMA`);
});
const senhaOk = computed(() =>
  cotaDeFato.value
    ? t(`${NS}.SENHA_OK`, { agente: nome.value })
    : t(`${NS}.SENHA_OK_SEM_AGENTE`)
);
const passos = computed(() => {
  const uma = recusa.value?.uma;
  const comNome = { seguradora: uma };
  return canManage.value
    ? [
        uma ? t(`${NS}.ARRUMAR_1_UMA`, comNome) : t(`${NS}.ARRUMAR_1`),
        t(`${NS}.ARRUMAR_2`),
        ...(conferidaDepois.value ? [] : [t(`${NS}.ARRUMAR_3`)]),
      ]
    : [
        uma
          ? t(`${NS}.ARRUMAR_SO_VE_1_UMA`, comNome)
          : t(`${NS}.ARRUMAR_SO_VE_1`),
        ...(conferidaDepois.value ? [] : [t(`${NS}.ARRUMAR_SO_VE_2`)]),
      ];
});
</script>

<template>
  <section
    v-if="recusa"
    data-recusa
    :data-passo-do-agente="props.noTopo || undefined"
    :data-passo="props.noTopo ? 'recusa' : undefined"
    :aria-labelledby="id"
    class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl"
    :class="
      props.noTopo
        ? 'bg-n-solid-1 text-n-slate-12'
        : 'bg-n-amber-2 ring-1 ring-inset ring-n-amber-6'
    "
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-amber-3 text-n-amber-11"
    >
      <span class="i-lucide-key-round size-5" />
    </span>
    <div class="flex flex-col gap-2 min-w-0">
      <p
        v-if="props.senhaAceita"
        data-recusa-senha-ok
        role="status"
        class="flex items-center gap-2 m-0 text-sm font-medium text-n-teal-11"
      >
        <span aria-hidden="true" class="i-lucide-check size-4 shrink-0" />
        {{ senhaOk }}
      </p>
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
      <p data-recusa-segue class="m-0 text-sm text-n-slate-12">
        {{ segue }}
      </p>
      <ol
        data-recusa-passos
        class="flex flex-col gap-1 m-0 text-sm list-decimal ps-5 text-n-slate-12"
      >
        <li v-for="passo in passos" :key="passo">{{ passo }}</li>
      </ol>
      <p
        v-if="conferidaDepois"
        data-recusa-conferida
        class="m-0 text-sm text-n-slate-11"
      >
        {{
          t(`${NS}.CONFERIDA`, {
            quando: quando(t, conexao.last_capability_scan_at),
          })
        }}
      </p>
      <p v-else-if="recusa.vista" class="m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.VISTA`, { quando: recusa.vista }) }}
      </p>
      <div v-if="props.noTopo && canManage" class="mt-1">
        <AgenteBotao
          data-passo-botao
          tamanho="lg"
          :variante="conferidaDepois ? 'contorno' : 'primario'"
          :carregando="enviando"
          :desabilitado="conferindo"
          @click="conferirAgora"
        >
          {{ t('INSURANCE.CONEXAO_NOVA.PRODUTOS.CONFERIR') }}
        </AgenteBotao>
      </div>
    </div>
  </section>
</template>
