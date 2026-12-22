<script setup>
// #4012 — o cartão "Seu link do Direct": o endereço para copiar, o QR Code e a mensagem de quem chega por ele. O link vem
// pronto: a pessoa só copia. Quem só pode ver também copia e baixa.
import { nextTick, ref, watch } from 'vue';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import BaixarQrCode from './BaixarQrCode.vue';
import EnderecoDoDireto from './EnderecoDoDireto.vue';
import MensagemDoLink from './MensagemDoLink.vue';

const props = defineProps({
  // O que o servidor diz; null enquanto abre.
  link: { type: Object, default: null },
  arroba: { type: String, default: '' },
  naoAbriu: { type: Boolean, default: false },
  abrindo: { type: Boolean, default: false },
  copiado: { type: Boolean, default: false },
  naoCopiou: { type: Boolean, default: false },
  podeMudar: { type: Boolean, default: false },
  // Copiar é o passo da vez: nenhuma outra decisão aberta na tela.
  daVez: { type: Boolean, default: false },
  // 'falta': as perguntas ainda não estão no Instagram, e quem é novo não recebe; 'numero': quantos chegaram; '' cala.
  recado: { type: String, default: '' },
  // (mensagem) => se salvou.
  salvar: { type: Function, required: true },
});
const emit = defineEmits(['copiar', 'baixou', 'abrir']);
const rascunho = defineModel('rascunho', { type: String, default: null });

const mensagem = ref(null);
const titulo = ref(null);
const endereco = ref(null);
// Já selecionado, o menu do computador traz "Copiar".
watch(
  () => props.naoCopiou,
  async recusou => {
    await nextTick();
    if (recusou) window.getSelection().selectAllChildren(endereco.value);
  }
);
// A tela mostra o endereço curto; quem copia à mão leva o link inteiro, com o código que traz a mensagem.
const copiarAMao = evento => {
  evento.clipboardData?.setData('text/plain', props.link.url);
  emit('baixou');
};
defineExpose({
  focar: () => titulo.value?.focus(),
  pendente: () => Boolean(mensagem.value?.pendente),
  salvarPendente: () => mensagem.value?.salvarPendente(),
});
</script>

<template>
  <section
    class="flex flex-col gap-5 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
    data-link-do-direto
    :aria-busy="(!link && !naoAbriu) || undefined"
  >
    <header class="flex flex-col gap-1">
      <h3
        ref="titulo"
        tabindex="-1"
        class="m-0 text-lg font-semibold text-n-slate-12 text-balance focus:outline-none"
      >
        {{ $t('INSTAGRAM_PORTAS.LINK.TITULO') }}
      </h3>
      <p class="m-0 text-sm leading-relaxed text-n-slate-11 text-pretty">
        {{ $t('INSTAGRAM_PORTAS.LINK.APOIO') }}
      </p>
    </header>

    <AvisoDaJornada
      v-if="naoAbriu"
      data-link-nao-abriu
      :titulo="$t('INSTAGRAM_PORTAS.LINK.NAO_ABRIU')"
      :texto="$t('INSTAGRAM_PORTAS.LINK.NAO_ABRIU_TEXTO')"
    >
      <template #acoes>
        <BotaoDaJornada
          :secundario="!daVez"
          icone="i-lucide-refresh-cw"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR')"
          :carregando="abrindo"
          data-abrir-link-de-novo
          @click="emit('abrir')"
        />
      </template>
    </AvisoDaJornada>
    <!-- Do tamanho do cartão pronto, para a tela não pular quando ele abre. -->
    <div v-else-if="!link" class="flex flex-col gap-6" aria-hidden="true">
      <div class="flex flex-col gap-5 sm:flex-row sm:gap-6">
        <div class="flex flex-col flex-1 gap-3">
          <span class="h-14 rounded-xl bg-n-slate-3" />
          <span class="w-2/3 h-4 rounded-lg bg-n-slate-3" />
        </div>
        <span
          class="self-center size-[10.5rem] shrink-0 rounded-xl bg-n-slate-3"
        />
      </div>
      <div class="flex flex-col gap-3 pt-6 border-t border-n-weak">
        <span class="w-1/3 h-4 rounded-lg bg-n-slate-3" />
        <span class="w-4/5 h-12 rounded-xl bg-n-slate-3" />
        <span class="w-2/3 h-4 rounded-lg bg-n-slate-3" />
      </div>
    </div>

    <template v-else>
      <div class="flex flex-col gap-5 sm:flex-row sm:items-start sm:gap-6">
        <div class="flex flex-col flex-1 min-w-0 gap-3">
          <!-- O endereço que não cabe ao lado do botão fica com a linha inteira, em vez de quebrar no meio do nome. -->
          <div
            class="flex flex-wrap items-center gap-2 p-1.5 rounded-xl bg-n-alpha-2 ring-1 ring-inset ring-n-weak"
          >
            <span
              ref="endereco"
              class="max-w-full px-2 py-1.5 text-base grow-[999] font-semibold text-n-slate-12 [overflow-wrap:anywhere]"
              :class="{
                'min-h-11 !py-2.5 select-all selection:bg-n-blue-5 selection:text-n-slate-12':
                  naoCopiou,
              }"
              data-endereco
              @copy.prevent="copiarAMao"
            >
              <template v-if="naoCopiou">{{ link.url }}</template>
              <EnderecoDoDireto v-else :endereco="link.endereco" />
            </span>
            <!-- A largura cabe em "Copiar" e em "Copiado": o botão não muda de linha com o toque. -->
            <BotaoDaJornada
              class="grow min-w-[7.25rem] !px-2.5"
              :secundario="!daVez || rascunho !== null || naoCopiou"
              :icone="copiado ? 'i-lucide-check' : 'i-lucide-copy'"
              :rotulo="
                copiado
                  ? $t('INSTAGRAM_PORTAS.LINK.COPIADO')
                  : $t('INSTAGRAM_PORTAS.LINK.COPIAR')
              "
              :aria-label="
                copiado
                  ? $t('INSTAGRAM_PORTAS.LINK.COPIADO')
                  : $t('INSTAGRAM_PORTAS.LINK.COPIAR_NOME')
              "
              data-copiar
              @click="emit('copiar')"
            />
          </div>
          <div role="status" :class="{ '-mt-3': !naoCopiou }">
            <p
              v-if="naoCopiou"
              class="m-0 text-sm leading-relaxed text-n-slate-12 text-pretty"
              data-nao-copiou
            >
              {{ $t('INSTAGRAM_PORTAS.LINK.NAO_COPIOU') }}
            </p>
          </div>
          <p class="m-0 text-sm leading-relaxed text-n-slate-11 text-pretty">
            {{ $t('INSTAGRAM_PORTAS.LINK.TESTE') }}
          </p>
          <span class="sr-only" role="status">
            {{ copiado ? $t('INSTAGRAM_PORTAS.LINK.COPIADO') : '' }}
          </span>
        </div>
        <BaixarQrCode
          class="shrink-0"
          :url="link.url"
          :nome="arroba"
          @baixou="emit('baixou')"
        />
      </div>

      <MensagemDoLink
        ref="mensagem"
        v-model:rascunho="rascunho"
        :mensagem="link.mensagem"
        :agente="link.agente || ''"
        :pode-mudar="podeMudar"
        :salvar="salvar"
      />
      <template v-if="rascunho === null">
        <AvisoDaJornada
          v-if="recado === 'falta'"
          tom="azul"
          icone="i-lucide-info"
          data-falta
          :titulo="$t('INSTAGRAM_PORTAS.LINK.FALTA')"
          :texto="$t('INSTAGRAM_PORTAS.LINK.FALTA_TEXTO')"
        />
        <p
          v-else-if="recado === 'numero'"
          class="m-0 text-sm font-medium leading-relaxed text-n-slate-12 text-pretty"
          data-chegadas
        >
          {{
            $t(
              'INSTAGRAM_PORTAS.LINK.CHEGADAS',
              { n: link.chegadas },
              link.chegadas
            )
          }}
        </p>
      </template>
    </template>
  </section>
</template>
