<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';

// #3622 — a voz acompanha o nome. Quando o nome muda, o servidor reavalia a voz (VozDoNome) e deixa um aviso em
// `agente.voz.aviso`, que esta linha mostra na página:
// - 'trocou': a voz veio do nome e mudou junto ("A voz de Victor agora é masculina"). "Entendi" só tira o aviso;
// - 'perguntar': a pessoa tinha escolhido a voz, e ela não muda sem pedir. Duas saídas: trocar para a sugerida ou
//   manter a de hoje. As duas gravam a escolha da pessoa (`config.voice`), e o aviso sai.
// Falha ao gravar: o aviso continua, com o erro e "Tentar de novo"; a voz não mudou.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
});

const { t } = useI18n();
const store = useStore();
const NS = 'AGENTS.JORNADA.PAGINA.VOZ_DO_NOME';
const base = `voz-${useId()}`;

const aviso = computed(() => props.agente.voz?.aviso || null);
const sugerida = computed(() => aviso.value?.voz);
// A voz de hoje: a gravada; sem nenhuma gravada, toca a feminina (Config.voice_for).
const atual = computed(() => props.agente.voz?.genero || 'feminina');
const genero = voz =>
  t(`${NS}.${voz === 'masculina' ? 'MASCULINA' : 'FEMININA'}`);

const salvando = ref('');
const falhou = ref(false);
const ultima = ref(null);

const texto = computed(() => {
  if (!aviso.value) return '';
  const params = { nome: props.nome, voz: genero(sugerida.value) };
  if (aviso.value.tipo === 'perguntar') {
    return t(`${NS}.PERGUNTAR`, { ...params, atual: genero(atual.value) });
  }
  return t(`${NS}.TROCOU`, params);
});

const gravar = async (qual, config, pronto) => {
  if (salvando.value) return;
  salvando.value = qual;
  falhou.value = false;
  ultima.value = { qual, config, pronto };
  try {
    await store.dispatch('autonomiaAgents/update', {
      id: props.agente.id,
      config,
    });
    if (pronto) useAlert(pronto);
  } catch {
    falhou.value = true;
  } finally {
    salvando.value = '';
  }
};

const entendi = () => gravar('entendi', { voz_aviso: null });
const trocar = () =>
  gravar(
    'trocar',
    { voice: sugerida.value },
    t(`${NS}.TROCADA`, { nome: props.nome, voz: genero(sugerida.value) })
  );
const manter = () =>
  gravar(
    'manter',
    { voice: atual.value },
    t(`${NS}.MANTIDA`, { nome: props.nome, voz: genero(atual.value) })
  );
const tentarDeNovo = () => {
  const { qual, config, pronto } = ultima.value;
  gravar(qual, config, pronto);
};
</script>

<template>
  <div
    v-if="aviso"
    data-linha="voz-do-nome"
    role="group"
    :aria-labelledby="`${base}-titulo`"
    class="flex flex-col gap-3 p-5"
  >
    <div
      class="flex flex-col gap-4 p-4 rounded-2xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6 sm:flex-row sm:items-center"
    >
      <div class="flex items-start flex-1 min-w-0 gap-3">
        <span
          class="grid rounded-full place-items-center size-10 shrink-0 bg-n-teal-3"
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
        class="flex flex-col gap-2 sm:flex-row shrink-0"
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
      <AgenteBotao
        v-else
        data-entendi-voz
        class="shrink-0"
        variante="contorno"
        :carregando="salvando === 'entendi'"
        @click="entendi"
      >
        {{ t(`${NS}.ENTENDI`) }}
      </AgenteBotao>
    </div>
    <AgenteErro
      v-if="falhou"
      :titulo="t(`${NS}.ERRO_TITULO`)"
      :garantia="t(`${NS}.ERRO_GARANTIA`)"
      :acao="t(`${NS}.TENTAR_DE_NOVO`)"
      :carregando="!!salvando"
      @acao="tentarDeNovo"
    />
  </div>
</template>
