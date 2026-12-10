<script setup>
import { computed, nextTick, ref, useId, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';

// #3622 — a voz acompanha o nome. Quando o nome muda, o servidor reavalia a voz (VozDoNome) e deixa um aviso em
// `agente.voz.aviso`, que esta linha mostra na página:
// - 'trocou': a voz veio do nome e mudou junto ("A voz de Victor mudou com o nome"). "Entendi" só tira o aviso;
//   "Voltar para voz feminina" desfaz a troca e grava a voz antiga como escolha da pessoa;
// - 'perguntar': a pessoa tinha escolhido a voz, e ela não muda sem pedir. Duas saídas: trocar para a sugerida ou
//   manter a de hoje. As duas gravam a escolha da pessoa (`config.voice`), e o aviso sai.
// Falha ao gravar a voz: o aviso continua, com o erro que diz a voz de hoje e "Tentar de novo"; na segunda falha seguida,
// o caminho que sobra (Mudar conversando). "Entendi" que falha só esconde o aviso na tela: ele volta na próxima visita.
// Ao aparecer, a linha rola para a vista (a gaveta do nome fecha e o aviso pode ficar abaixo da dobra); ao sair, o foco
// vai para `focoDepois` (o título da linha seguinte), para não cair no começo da página.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  focoDepois: { type: String, default: '' },
});

const { t } = useI18n();
const store = useStore();
const NS = 'AGENTS.JORNADA.PAGINA.VOZ_DO_NOME';
const base = `voz-${useId()}`;
const linha = useTemplateRef('linha');

const escondido = ref(false);
const aviso = computed(() =>
  escondido.value ? null : props.agente.voz?.aviso || null
);
const sugerida = computed(() => aviso.value?.voz);
// A voz de hoje: a gravada; sem nenhuma gravada, toca a feminina (Config.voice_for).
const atual = computed(() => props.agente.voz?.genero || 'feminina');
// No 'trocou', a voz de antes da troca: a outra.
const antiga = computed(() =>
  sugerida.value === 'masculina' ? 'feminina' : 'masculina'
);
const genero = voz =>
  t(`${NS}.${voz === 'masculina' ? 'MASCULINA' : 'FEMININA'}`);

const salvando = ref('');
const falhas = ref(0);
const ultima = ref(null);

const texto = computed(() => {
  if (!aviso.value) return '';
  const params = { nome: props.nome, voz: genero(sugerida.value) };
  if (aviso.value.tipo === 'perguntar') {
    return t(`${NS}.PERGUNTAR`, { ...params, atual: genero(atual.value) });
  }
  return t(`${NS}.TROCOU`, params);
});

const garantia = computed(() => {
  const hoje = t(`${NS}.ERRO_GARANTIA`, {
    nome: props.nome,
    voz: genero(atual.value),
  });
  return falhas.value > 1 ? `${hoje} ${t(`${NS}.ERRO_CAMINHO`)}` : hoje;
});

const levarOFoco = async () => {
  await nextTick();
  if (props.focoDepois) document.getElementById(props.focoDepois)?.focus();
};

const gravar = async (qual, config, pronto) => {
  if (salvando.value) return;
  salvando.value = qual;
  ultima.value = { qual, config, pronto };
  try {
    await store.dispatch('autonomiaAgents/update', {
      id: props.agente.id,
      config,
    });
    falhas.value = 0;
    if (pronto) useAlert(pronto);
    levarOFoco();
  } catch {
    if (qual === 'entendi') {
      escondido.value = true;
      levarOFoco();
    } else {
      falhas.value += 1;
    }
  } finally {
    salvando.value = '';
  }
};

const entendi = () => gravar('entendi', { voz_aviso: null });
const escolher = (qual, voz, mensagem) =>
  gravar(
    qual,
    { voice: voz },
    t(`${NS}.${mensagem}`, { nome: props.nome, voz: genero(voz) })
  );
const trocar = () => escolher('trocar', sugerida.value, 'TROCADA');
const manter = () => escolher('manter', atual.value, 'MANTIDA');
const voltar = () => escolher('voltar', antiga.value, 'TROCADA');
const tentarDeNovo = () => {
  const { qual, config, pronto } = ultima.value;
  gravar(qual, config, pronto);
};

// Um aviso novo (outra troca de nome) aparece de novo, mesmo que o anterior tenha sido escondido na tela.
watch(
  () => props.agente.voz?.aviso,
  async (novo, antes) => {
    if (novo && antes && novo !== antes) escondido.value = false;
    if (!novo) return;
    await nextTick();
    linha.value?.scrollIntoView?.({ block: 'nearest', behavior: 'smooth' });
  },
  { immediate: true }
);
</script>

<template>
  <div
    v-if="aviso"
    ref="linha"
    data-linha="voz-do-nome"
    role="group"
    :aria-labelledby="`${base}-titulo`"
    class="flex flex-col gap-3 p-5"
  >
    <div
      class="flex flex-col gap-4 p-4 rounded-2xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6"
    >
      <div class="flex items-start gap-3">
        <span
          class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
          aria-hidden="true"
        >
          <span class="i-lucide-audio-lines size-5 text-n-teal-11" />
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <h3
            :id="`${base}-titulo`"
            class="m-0 text-sm font-semibold text-n-slate-12"
          >
            {{
              t(
                `${NS}.${aviso.tipo === 'perguntar' ? 'TITULO_PERGUNTAR' : 'TITULO_TROCOU'}`,
                { nome }
              )
            }}
          </h3>
          <p data-texto-voz class="m-0 text-sm text-n-slate-11">
            {{ texto }}
          </p>
        </div>
      </div>
      <div
        v-if="aviso.tipo === 'perguntar'"
        class="flex flex-col gap-2 sm:flex-row sm:pl-12"
      >
        <AgenteBotao
          data-trocar-voz
          :carregando="salvando === 'trocar'"
          @click="trocar"
        >
          {{ t(`${NS}.TROCAR`, { voz: genero(sugerida) }) }}
        </AgenteBotao>
        <AgenteBotao
          data-manter-voz
          variante="contorno"
          :carregando="salvando === 'manter'"
          @click="manter"
        >
          {{ t(`${NS}.MANTER`, { voz: genero(atual) }) }}
        </AgenteBotao>
      </div>
      <div v-else class="flex flex-col gap-2 sm:flex-row sm:pl-12">
        <AgenteBotao
          data-entendi-voz
          :carregando="salvando === 'entendi'"
          @click="entendi"
        >
          {{ t(`${NS}.ENTENDI`) }}
        </AgenteBotao>
        <AgenteBotao
          data-voltar-voz
          variante="contorno"
          :carregando="salvando === 'voltar'"
          @click="voltar"
        >
          {{ t(`${NS}.VOLTAR`, { voz: genero(antiga) }) }}
        </AgenteBotao>
      </div>
    </div>
    <AgenteErro
      v-if="falhas > 0"
      :titulo="t(`${NS}.ERRO_TITULO`)"
      :garantia="garantia"
      :acao="t(`${NS}.TENTAR_DE_NOVO`)"
      :carregando="!!salvando"
      @acao="tentarDeNovo"
    />
  </div>
</template>
