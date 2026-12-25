<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../AgenteBotao.vue';
import AgentesEtapas from '../AgentesEtapas.vue';
import CelularConversa from '../CelularConversa.vue';

// #1181 PR2 (protótipo T06) — o momento de sucesso: o agente já atende no canal escolhido. O herói
// navy diz onde e quando, o que acontece quando não souber e, se houve troca, quem saiu do canal.
// O celular repete a última pergunta e resposta do teste. "Ver {nome}" abre a página do agente; no
// celular as ações ficam fixas embaixo.
const props = defineProps({
  nome: { type: String, required: true },
  canal: { type: String, default: '' },
  quando: { type: String, default: 'always' },
  saiu: { type: String, default: '' },
  ultimo: { type: Object, default: null },
  empresa: { type: String, default: '' },
  celular: { type: Boolean, default: false },
  // Copiloto da equipe (#1494): ajuda a equipe dentro das conversas, sem canal e sem cliente.
  interno: { type: Boolean, default: false },
  // #1433 (tema 13): agente da equipe. Título "{nome} já está trabalhando" e o bloco "Onde {nome} trabalha"
  // vem de quem chama, no slot, embaixo do herói.
  equipe: { type: Boolean, default: false },
  // Tema 14 (#1434): o ajudante (também interno). Quem ele ajuda vem de quem chama, no slot.
  ajudante: { type: Boolean, default: false },
  // #4066: embaixo do herói vem um passo que falta, com o botão dele: "Ver {nome}" deixa de ser a ação principal.
  comPasso: { type: Boolean, default: false },
  // #4229: a frase de quem recebe quando ele não souber. Vazia quando ninguém recebe: a tela não promete.
  quemRecebe: { type: String, default: '' },
  // #4147: o canal escolhido está desconectado: ninguém fala com o agente até conectar, e o passo embaixo faz isso.
  desconectado: { type: Boolean, default: false },
  // O tipo dele, como em `canal` das caixas ('whatsapp', 'instagram', …). No título basta o tipo: o nome vem logo embaixo.
  tipoDoCanal: { type: String, default: 'whatsapp' },
});

const emit = defineEmits(['ver', 'voltar']);

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.CRIAR.PRONTO';

const valores = computed(() => ({ nome: props.nome, canal: props.canal }));

const titulo = computed(() => {
  if (props.ajudante) return t(`${NS}.TITULO_AJUDANTE`, valores.value);
  if (props.interno) return t(`${NS}.TITULO_COPILOTO`, valores.value);
  if (props.equipe)
    return t('AGENTS.JORNADA.ONDE.PRONTO_TITULO', valores.value);
  if (props.desconectado)
    return t(`${NS}.TITULO_DESCONECTADO`, {
      nome: props.nome,
      canal: t(`${NS}.TIPO.${props.tipoDoCanal.toUpperCase()}`),
    });
  return props.canal
    ? t(`${NS}.TITULO`, valores.value)
    : t(`${NS}.TITULO_SEM_CANAL`, valores.value);
});

const QUANDO = {
  business_hours: 'DENTRO',
  outside_business_hours: 'FORA',
};
const agora = computed(() => {
  if (!props.canal) return '';
  const chave = QUANDO[props.quando] || 'AGORA';
  return t(
    `${NS}.${props.desconectado ? `DESCONECTADO_${chave}` : chave}`,
    valores.value
  );
});

const quemPergunta = computed(() => {
  if (props.ajudante) return 'principal';
  return props.interno ? 'equipe' : 'cliente';
});

const textoDoQueFaz = computed(() => {
  if (props.ajudante) return t(`${NS}.EQUIPE_AJUDANTE`, { nome: props.nome });
  return props.interno
    ? t(`${NS}.EQUIPE_COPILOTO`, { nome: props.nome })
    : props.quemRecebe;
});

const estadoDoCelular = computed(() => {
  const nome = { nome: props.nome };
  if (props.ajudante) {
    return t('AGENTS.JORNADA.CRIAR.CONFIRA.AJUDA_AOS_AGENTES', nome);
  }
  return props.interno
    ? t('AGENTS.JORNADA.CRIAR.CONFIRA.AJUDA_DA_EQUIPE', nome)
    : t('AGENTS.JORNADA.CRIAR.CONFIRA.ATENDIDO_POR', nome);
});

const varianteDoVer = computed(() => {
  if (props.celular) return props.comPasso ? 'contorno' : 'primario';
  return props.comPasso ? 'contorno-branco' : 'branco';
});

// No celular, com um passo a dar, o exemplo sai: o botão do passo cabe na primeira tela.
const mostraExemplo = computed(
  () => Boolean(props.ultimo) && !(props.celular && props.comPasso)
);

const conversa = computed(() =>
  props.ultimo
    ? [
        {
          de: quemPergunta.value,
          texto: props.ultimo.pergunta,
        },
        { de: 'agente', texto: props.ultimo.resposta },
      ]
    : []
);
</script>

<template>
  <div
    class="flex flex-col w-full max-w-4xl px-4 py-6 mx-auto md:px-6"
    :class="celular ? 'gap-4 pb-44' : 'gap-6'"
  >
    <AgentesEtapas :atual="4" />
    <section
      data-heroi
      aria-labelledby="pronto-titulo"
      class="relative overflow-clip rounded-3xl bg-[#0D2344] dark:bg-[#12305E] text-white px-6 py-6 md:px-10 md:py-10"
    >
      <span
        aria-hidden="true"
        class="absolute rounded-full pointer-events-none -end-16 -top-24 size-80 border-[3rem] border-n-blue-9 opacity-15"
      />
      <div
        class="relative grid items-center gap-8"
        :class="mostraExemplo ? 'md:grid-cols-[1fr_18rem]' : ''"
      >
        <div class="flex flex-col gap-4">
          <span
            aria-hidden="true"
            class="grid rounded-full place-items-center size-12"
            :class="
              desconectado
                ? 'bg-n-amber-9 text-n-heroi'
                : 'bg-n-teal-9 text-white dark:text-n-slate-1'
            "
          >
            <span
              class="size-6"
              :class="desconectado ? 'i-lucide-unplug' : 'i-lucide-check'"
            />
          </span>
          <h1
            id="pronto-titulo"
            tabindex="-1"
            class="m-0 text-3xl font-bold leading-tight tracking-tight text-white outline-none"
          >
            {{ titulo }}
          </h1>
          <div class="flex flex-col gap-2 text-base leading-relaxed">
            <p v-if="agora" data-agora class="m-0 text-white/90">
              {{ agora }}
            </p>
            <p v-if="textoDoQueFaz" data-que-faz class="m-0 text-white/90">
              {{ textoDoQueFaz }}
            </p>
            <p v-if="saiu && canal" data-saiu class="m-0 text-white/80">
              {{ t(`${NS}.TROCA`, { outro: saiu, canal }) }}
            </p>
          </div>
          <div
            data-acoes
            class="flex flex-wrap items-center gap-4"
            :class="
              celular
                ? 'fixed inset-x-0 bottom-0 z-20 flex-col items-stretch py-4 pe-4 ps-20 border-t bg-n-solid-1 border-n-weak'
                : ''
            "
          >
            <AgenteBotao
              data-ver
              :variante="varianteDoVer"
              tamanho="xl"
              :bloco="celular"
              icone-direita="i-lucide-arrow-right"
              @click="emit('ver')"
            >
              {{ t(`${NS}.VER`, { nome }) }}
            </AgenteBotao>
            <button
              type="button"
              data-voltar
              class="font-semibold underline min-h-11 focus-visible:outline focus-visible:outline-2"
              :class="
                celular
                  ? 'text-n-blue-11 focus-visible:outline-n-blue-11'
                  : 'text-white focus-visible:outline-white'
              "
              @click="emit('voltar')"
            >
              {{ t('AGENTS.JORNADA.CRIAR.VOLTAR') }}
            </button>
          </div>
        </div>
        <CelularConversa
          v-if="mostraExemplo"
          data-celular
          :mensagens="conversa"
          :nome="interno ? nome : empresa || nome"
          :estado="estadoDoCelular"
        />
      </div>
    </section>
    <slot />
  </div>
</template>
