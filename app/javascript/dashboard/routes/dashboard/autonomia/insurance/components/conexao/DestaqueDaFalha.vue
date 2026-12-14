<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import AjudaDaCotacao from './AjudaDaCotacao.vue';
import RecadoParaQuemCuida from './RecadoParaQuemCuida.vue';
import SenhaNova from './SenhaNova.vue';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useFalhaDaConexao } from './useFalhaDaConexao';
import { FAILURE_CAUSES } from '../../insuranceContract';

// #3703 PR 3 e 5 — o destaque do topo nas telas de falha e de quem não pode conectar aqui: o problema e o passo que
// resolve (tentar de novo, digitar a senha, pedir ao suporte, mandar o recado a quem cuida), ou o "a gente está
// resolvendo sozinho" com o prazo. Os textos saem de useFalhaDaConexao.
const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA.FALHA';
const { config } = useFalhaDaConexao();
const { conexao, ocupado, trocar, retomar } = useConexaoDaCotacao();
const globalConfig = useMapGetter('globalConfig/get');

const destaque = computed(() => config.value?.destaque);

const TOM = {
  ambar: 'bg-n-amber-3 text-n-amber-11',
  rubi: 'bg-n-ruby-3 text-n-ruby-11',
  azul: 'bg-n-blue-3 text-n-blue-11',
};

// O rodapé do "Pedir ajuda" diz o que o botão abre: o e-mail pronto, ou a Central de Ajuda sem endereço na instalação
// (Codex r3, achado 4: a tela não promete um e-mail que não vai abrir).
const rodapeDaAjuda = computed(() =>
  globalConfig.value?.whatsappConnectionHelpEmail?.trim()
    ? t(`${NS}.SUPORTE.RODAPE_EMAIL`)
    : t(`${NS}.SUPORTE.RODAPE_CENTRAL`)
);
const rodape = computed(() =>
  destaque.value?.rodapeDaAjuda ? rodapeDaAjuda.value : destaque.value?.rodape
);

// ---- Vagas: "Já liberei, tentar agora" chama o reconectar (síncrono no servidor, até ~15 s) ----
const tentando = ref(false);
// '' | 'AINDA' (o Aggilizador continua sem vaga) | 'NAO_DEU' (o pedido não voltou)
const resultado = ref('');
watch(
  () => config.value?.destaque?.titulo,
  () => {
    if (!tentando.value) resultado.value = '';
  }
);
const tentarAgora = async () => {
  tentando.value = true;
  ocupado.value = true;
  resultado.value = '';
  try {
    const { data } = await AutonomiaInsuranceAPI.reconnect();
    trocar(data.payload);
    // O reconectar só entra; na primeira conexão (nada lido ainda), a leitura dos produtos começa aqui, e a tela
    // mostra as etapas até ficar pronta (Codex r1).
    if (
      conexao.value.status === 'ready' &&
      !conexao.value.failure?.cause &&
      !conexao.value.last_capability_scan_at
    ) {
      const lida = await AutonomiaInsuranceAPI.rescan();
      trocar(lida.data.payload);
    }
    retomar();
    if (conexao.value.failure?.cause === FAILURE_CAUSES.SESSIONS_FULL) {
      resultado.value = 'AINDA';
    }
  } catch (e) {
    resultado.value = 'NAO_DEU';
  } finally {
    tentando.value = false;
    ocupado.value = false;
  }
};
const ajudaNoRodape = computed(
  () =>
    destaque.value?.acao === 'ajuda' &&
    destaque.value.ajuda?.variante === 'link'
);
</script>

<template>
  <SenhaNova
    v-if="destaque && destaque.acao === 'senha'"
    data-destaque-da-falha
    :titulo="destaque.titulo"
    :texto="destaque.texto"
    :botao="t(`${NS}.RECUSADO.BOTAO`)"
    :rotulo-da-senha="t('INSURANCE.CONEXAO_NOVA.FORM.SENHA')"
    fechado
    com-ajuda
  />
  <div
    v-else-if="destaque"
    data-destaque-da-falha
    class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-xl shrink-0 size-10"
      :class="TOM[destaque.tom] || TOM.ambar"
    >
      <span class="size-5" :class="destaque.icone" />
    </span>
    <div class="flex flex-col flex-1 gap-2 min-w-0">
      <h2 data-titulo-da-falha class="m-0 text-base font-semibold">
        {{ destaque.titulo }}
      </h2>
      <p v-if="destaque.texto" class="m-0 text-sm text-n-slate-11">
        {{ destaque.texto }}
      </p>

      <div v-if="destaque.acao === 'tentar'" class="flex flex-col gap-2 mt-1">
        <div>
          <AgenteBotao
            data-tentar-agora
            tamanho="lg"
            icone="i-lucide-refresh-cw"
            :carregando="tentando"
            :desabilitado="ocupado && !tentando"
            :rotulo-carregando="t(`${NS}.VAGAS.TENTANDO`)"
            @click="tentarAgora"
          >
            {{ t(`${NS}.VAGAS.TENTAR`) }}
          </AgenteBotao>
        </div>
        <p
          v-if="resultado"
          data-resultado-da-tentativa
          :data-resultado="resultado"
          role="status"
          class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
        >
          <span
            aria-hidden="true"
            class="i-lucide-info size-4 mt-0.5 shrink-0 text-n-amber-11"
          />
          {{ t(`${NS}.VAGAS.${resultado}`) }}
        </p>
      </div>

      <div v-else-if="destaque.acao === 'recado'" class="mt-1">
        <RecadoParaQuemCuida :recado="destaque.recado" />
      </div>

      <!-- Ajuda em link (a gente ainda tenta sozinho): na mesma linha do rodapé, não solta embaixo do texto. -->
      <div
        v-else-if="ajudaNoRodape"
        class="flex flex-wrap items-center mt-1 gap-x-3 gap-y-1"
      >
        <p
          v-if="rodape"
          data-rodape-da-falha
          class="m-0 text-sm text-n-slate-11"
        >
          {{ rodape }}
        </p>
        <AjudaDaCotacao
          :motivo="destaque.ajuda.motivo"
          variante="link"
          :rotulo="destaque.ajuda.rotulo || ''"
        />
      </div>

      <div v-else-if="destaque.acao === 'ajuda'" class="mt-1">
        <AjudaDaCotacao
          :motivo="destaque.ajuda.motivo"
          :variante="destaque.ajuda.variante"
          :rotulo="destaque.ajuda.rotulo || ''"
        />
      </div>

      <p
        v-if="rodape && !ajudaNoRodape"
        data-rodape-da-falha
        class="m-0 text-sm text-n-slate-11"
      >
        {{ rodape }}
      </p>
    </div>
  </div>
</template>
