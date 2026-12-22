<script setup>
// #4012 — o @ do Instagram mudou e o link também: o antigo, o novo e o que fazer. Só some com "Já troquei".
import { nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import BaixarQrCode from './BaixarQrCode.vue';
import EnderecoDoDireto from './EnderecoDoDireto.vue';

const props = defineProps({
  link: { type: Object, required: true },
  arroba: { type: String, default: '' },
  copiado: { type: Boolean, default: false },
  // O navegador recusou a cópia: o endereço inteiro fica à mão para copiar.
  naoCopiou: { type: Boolean, default: false },
  // () => se deu.
  trocou: { type: Function, required: true },
});
const emit = defineEmits(['copiar', 'baixou']);

const { t } = useI18n();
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

const esperando = ref(false);
const jaTroquei = async () => {
  esperando.value = true;
  const deu = await props.trocou();
  esperando.value = false;
  if (!deu) useAlert(t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_SALVOU.TITULO'));
};
</script>

<template>
  <AvisoDaJornada
    icone="i-lucide-at-sign"
    data-arroba-mudou
    :titulo="$t('INSTAGRAM_PORTAS.LINK.MUDOU.TITULO')"
    :texto="$t('INSTAGRAM_PORTAS.LINK.MUDOU.TEXTO')"
  >
    <dl
      class="grid gap-x-3 gap-y-1 m-0 text-base grid-cols-[auto_minmax(0,1fr)] text-n-slate-12"
    >
      <dt class="font-normal text-n-slate-11">
        {{ $t('INSTAGRAM_PORTAS.LINK.MUDOU.ANTIGO') }}
      </dt>
      <dd class="m-0 [overflow-wrap:anywhere]" data-antigo>
        <s>{{ link.antigo }}</s>
      </dd>
      <dt class="font-normal text-n-slate-11" :class="{ 'py-2.5': naoCopiou }">
        {{ $t('INSTAGRAM_PORTAS.LINK.MUDOU.NOVO') }}
      </dt>
      <dd
        ref="endereco"
        class="m-0 font-semibold [overflow-wrap:anywhere]"
        :class="{
          'min-h-11 py-2.5 select-all selection:bg-n-blue-5 selection:text-n-slate-12':
            naoCopiou,
        }"
        data-novo
        @copy.prevent="copiarAMao"
      >
        <template v-if="naoCopiou">{{ link.url }}</template>
        <EnderecoDoDireto v-else :endereco="link.endereco" />
      </dd>
    </dl>
    <div role="status" :class="{ '-mt-3': !naoCopiou }">
      <p
        v-if="naoCopiou"
        class="m-0 text-base leading-relaxed text-n-slate-12 text-pretty"
        data-novo-nao-copiou
      >
        {{ $t('INSTAGRAM_PORTAS.LINK.NAO_COPIOU') }}
      </p>
    </div>
    <template #acoes>
      <BotaoDaJornada
        :secundario="naoCopiou"
        :icone="copiado ? 'i-lucide-check' : 'i-lucide-copy'"
        :rotulo="
          copiado
            ? $t('INSTAGRAM_PORTAS.LINK.COPIADO')
            : $t('INSTAGRAM_PORTAS.LINK.MUDOU.COPIAR')
        "
        data-copiar-novo
        @click="emit('copiar')"
      />
      <BotaoDaJornada
        secundario
        icone="i-lucide-check"
        :rotulo="$t('INSTAGRAM_PORTAS.LINK.MUDOU.TROQUEI')"
        :carregando="esperando"
        data-ja-troquei
        @click="jaTroquei"
      />
      <BaixarQrCode
        class="!items-start sm:ms-2"
        sem-desenho
        :url="link.url"
        :nome="arroba"
        @baixou="emit('baixou')"
      />
    </template>
  </AvisoDaJornada>
</template>
