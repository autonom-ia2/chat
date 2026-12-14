<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import { precisaDeVoce } from '../../utils/estadoDoMaterial';
import {
  ACEITA_ARQUIVO,
  MAX_INSTRUCAO,
  erroDoArquivo,
  nomeDaFonte,
} from '../../utils/pagina';

// #3306 — mudar o que sabe o agente que só responde comentários: o mesmo texto e os mesmos arquivos da criação. Nada muda
// até "Salvar". Se falhar no meio, o que já foi salvo sai da lista do que falta, e tentar de novo manda só o resto.
const props = defineProps({
  agente: { type: Object, required: true },
  // Os materiais dele (autonomiaSources).
  fontes: { type: Array, default: () => [] },
  // #3442: aberta de dentro do cuidado de um post ou anúncio (`onde`). Se ele responde em mais de um, diz antes que o que
  // mudar vale em todos e, com `comArquivo`, leva ao "Arquivo para eu ler", o que é só daquele.
  doCuidado: { type: Boolean, default: false },
  onde: { type: String, default: 'post' },
  comArquivo: { type: Boolean, default: false },
});
const emit = defineEmits(['fechar', 'soDeste']);

const { t } = useI18n();
const store = useStore();
const NS = 'AGENTS.AGENTE_DO_POST.SO_COMENTARIOS';
const texto = ref(props.agente.instruction || '');
const tirados = ref([]);
const novos = ref([]);
const seletor = ref(null);
const arquivoErrado = ref('');
const salvando = ref(false);
const falhou = ref(false);

const lugares = computed(() => (props.agente.cuida || []).length);
const avisaOndeVale = computed(() => props.doCuidado && lugares.value > 1);
const ONDE = computed(() => (props.onde === 'anuncio' ? 'ANUNCIO' : 'POST'));

// #3442: sair (fundo, Esc, X ou "Arquivo para eu ler") com algo mudado pergunta antes: o que foi escrito sumiria.
const mudou = computed(
  () =>
    texto.value !== (props.agente.instruction || '') ||
    novos.value.length > 0 ||
    tirados.value.length > 0
);
const saindo = ref(null);
const podeFechar = () => {
  if (!mudou.value) return true;
  saindo.value = () => emit('fechar');
  return false;
};
const irParaOArquivo = () => {
  if (!mudou.value) {
    emit('soDeste');
    return;
  }
  saindo.value = () => emit('soDeste');
};

const ficam = computed(() =>
  props.fontes.filter(fonte => !tirados.value.includes(fonte.id))
);
const arquivos = computed(() => [
  ...ficam.value.map(fonte => ({
    key: `fonte-${fonte.id}`,
    nome: nomeDaFonte(fonte),
    ruim: precisaDeVoce(fonte),
    tirar: () => tirados.value.push(fonte.id),
  })),
  ...novos.value.map((arquivo, indice) => ({
    key: `novo-${indice}`,
    nome: arquivo.name,
    tirar: () => novos.value.splice(indice, 1),
  })),
]);

const escolher = evento => {
  const [arquivo] = evento.target.files;
  evento.target.value = '';
  if (!arquivo) return;
  arquivoErrado.value = erroDoArquivo(arquivo);
  if (!arquivoErrado.value) novos.value.push(arquivo);
};

const agentId = props.agente.id;
const emOrdem = (itens, acao) =>
  itens.reduce(
    (antes, item) => antes.then(() => acao(item)),
    Promise.resolve()
  );
const salvar = async () => {
  if (salvando.value) return;
  salvando.value = true;
  falhou.value = false;
  try {
    if (texto.value !== (props.agente.instruction || '')) {
      await store.dispatch('autonomiaAgents/update', {
        id: agentId,
        mode: 'manual',
        instruction: texto.value,
      });
    }
    await emOrdem([...novos.value], async arquivo => {
      await store.dispatch('autonomiaSources/create', {
        agentId,
        descriptor: { file: arquivo, kind: 'knowledge' },
      });
      novos.value.shift();
    });
    await emOrdem([...tirados.value], async sourceId => {
      await store.dispatch('autonomiaSources/remove', { agentId, sourceId });
      tirados.value.shift();
    });
    useAlert(
      avisaOndeVale.value
        ? t(`${NS}.MUDAR.SALVO_TODOS`, {
            nome: props.agente.name,
            n: lugares.value,
          })
        : t(`${NS}.MUDAR.SALVO`)
    );
    emit('fechar');
  } catch {
    falhou.value = true;
  } finally {
    salvando.value = false;
  }
};
</script>

<template>
  <AgenteGaveta
    :titulo="t(`${NS}.MUDAR.TITULO`, { nome: agente.name })"
    :pode-fechar="podeFechar"
    guarda-no-x
    @fechar="emit('fechar')"
  >
    <div
      v-if="avisaOndeVale"
      data-mudar-onde-vale
      class="flex items-start gap-3 rounded-xl bg-n-amber-2 p-4 ring-1 ring-inset ring-n-amber-6"
    >
      <span
        class="i-lucide-info mt-0.5 size-5 shrink-0 text-n-amber-11"
        aria-hidden="true"
      />
      <div class="flex min-w-0 flex-col gap-2">
        <p class="m-0 text-sm font-medium leading-6 text-n-slate-12">
          {{
            t(`${NS}.MUDAR.ONDE_VALE_${ONDE}`, {
              nome: agente.name,
              n: lugares,
            })
          }}
        </p>
        <AgenteBotao
          v-if="comArquivo"
          data-mudar-so-deste
          variante="branco"
          icone="i-lucide-file-text"
          class="w-fit"
          :desabilitado="salvando"
          @click="irParaOArquivo"
        >
          {{ t(`${NS}.MUDAR.SO_DESTE_${ONDE}`) }}
        </AgenteBotao>
      </div>
    </div>
    <p class="m-0 text-base leading-6 text-n-slate-11">
      {{ t(`${NS}.MUDAR.TEXTO`) }}
    </p>
    <textarea
      v-model="texto"
      data-mudar-texto
      rows="8"
      :maxlength="MAX_INSTRUCAO"
      :readonly="salvando"
      :aria-label="t(`${NS}.MUDAR.TITULO`, { nome: agente.name })"
      class="!mb-0 min-h-48 w-full shrink-0 resize-y rounded-xl border-0 bg-n-solid-1 px-3 py-2 text-base leading-6 text-n-slate-12 ring-1 ring-inset ring-n-weak focus:outline-none focus:ring-2 focus:ring-n-brand"
    />
    <div
      v-for="arquivo in arquivos"
      :key="arquivo.key"
      class="flex flex-col gap-1"
    >
      <span
        data-arquivo
        class="inline-flex items-center max-w-full gap-2 text-sm font-medium w-fit rounded-xl ps-4 bg-n-alpha-2 text-n-slate-12"
      >
        <span class="i-lucide-paperclip size-4 shrink-0" aria-hidden="true" />
        <span class="truncate">{{ arquivo.nome }}</span>
        <button
          type="button"
          data-tirar
          :disabled="salvando"
          :aria-label="t(`${NS}.SABER.TIRAR`, { nome: arquivo.nome })"
          class="grid bg-transparent border-0 rounded-xl size-11 place-items-center shrink-0 text-n-slate-11 hover:bg-n-alpha-2"
          @click="arquivo.tirar()"
        >
          <span class="i-lucide-x size-4" aria-hidden="true" />
        </button>
      </span>
      <span
        v-if="arquivo.ruim"
        data-arquivo-ruim
        class="text-sm font-medium text-n-ruby-11"
      >
        {{ t(`${NS}.MUDAR.ARQUIVO_RUIM`) }}
      </span>
    </div>
    <input
      ref="seletor"
      data-arquivo-campo
      type="file"
      :accept="ACEITA_ARQUIVO"
      class="hidden"
      @change="escolher"
    />
    <AgenteBotao
      variante="contorno"
      icone="i-lucide-paperclip"
      class="w-fit"
      :desabilitado="salvando"
      @click="seletor.click()"
    >
      {{ t(`${NS}.SABER.ARQUIVO`) }}
    </AgenteBotao>
    <p
      v-if="arquivoErrado"
      data-arquivo-errado
      role="alert"
      class="m-0 text-sm font-medium text-n-ruby-11"
    >
      {{ t(arquivoErrado) }}
    </p>
    <template #rodape>
      <div
        v-if="saindo"
        data-mudar-saindo
        role="alert"
        class="flex flex-col gap-3 sm:flex-row sm:items-center"
      >
        <p
          class="m-0 text-base font-medium leading-6 text-n-slate-12 sm:flex-1"
        >
          {{ t(`${NS}.MUDAR.SAIR_TITULO`) }}
        </p>
        <AgenteBotao data-mudar-sair variante="perigo" @click="saindo()">
          {{ t(`${NS}.MUDAR.SAIR_SIM`) }}
        </AgenteBotao>
        <AgenteBotao
          data-mudar-ficar
          variante="contorno"
          @click="saindo = null"
        >
          {{ t(`${NS}.MUDAR.SAIR_NAO`) }}
        </AgenteBotao>
      </div>
      <AgenteErro
        v-else-if="falhou"
        data-erro
        :titulo="t('AGENTS.JORNADA.PAGINA.SABE.ERRO')"
        :garantia="t(`${NS}.SABER.ERRO_GARANTIA`)"
        :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
        @acao="salvar"
      />
      <AgenteBotao
        v-else
        data-salvar
        tamanho="lg"
        class="sm:w-fit"
        :carregando="salvando"
        @click="salvar"
      >
        {{ t(`${NS}.MUDAR.SALVAR`) }}
      </AgenteBotao>
    </template>
  </AgenteGaveta>
</template>
