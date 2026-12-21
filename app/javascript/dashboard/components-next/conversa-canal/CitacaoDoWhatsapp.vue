<script setup>
// #1702: a mensagem respondida, dentro do balão, como no WhatsApp: faixa colorida à
// esquerda, o nome de quem escreveu na mesma cor, o texto em até três linhas e a
// miniatura da foto à direita. Verde para a empresa, roxo para o cliente. A prévia
// pode trazer link: ele vira texto (a citação inteira é um botão, e link dentro de
// botão ganharia foco à toa); o toque na citação leva à mensagem.
// #1709: a citação "solta" (citacaoSolta.js) é de mensagem que não está nesta
// conversa: o mesmo desenho, com o ícone do anexo, e sem o toque (não há aonde ir).
// Trecho não conferido (só o aparelho do cliente o mandou): sem nome, faixa cinza e o
// aviso embaixo, porque o autor que veio junto pode ter sido forjado.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { MESSAGE_TYPES } from '../message/constants';
import { FORMATOS, formatarNoFormato } from './useFormatoDoWhatsapp';
import { useCaixaDoConector } from './useCaixaDoConector';
import { useTextoDoGrupo } from './nomeNoGrupo';
import { useEcoDoCelular } from './useEcoDoCelular';
import {
  ICONES_DO_ANEXO,
  NOMES_DO_ANEXO,
  iconeDoAnexoCitado,
  miniaturaDoAnexoCitado,
} from './citacaoDoAnexo';

const props = defineProps({
  mensagem: { type: Object, default: null },
  previa: { type: String, default: '' },
  // Resultado de citacaoSolta(); no lugar de `mensagem` e `previa`.
  solta: { type: Object, default: null },
  // Sem ir a lugar nenhum (a citação em cima da caixa de resposta): sem papel de botão.
  inerte: { type: Boolean, default: false },
  // Nome do cliente da conversa, para a citação solta de mensagem dele.
  nomeDoCliente: { type: String, default: '' },
  // A caixa do balão que cita, para a citação solta (a de `mensagem` vem nela).
  inboxId: { type: Number, default: null },
});
const emit = defineEmits(['ir']);
const { t } = useI18n();
const ehDoConector = useCaixaDoConector();
const textoDoGrupo = useTextoDoGrupo();
const eco = useEcoDoCelular(
  () => props.mensagem?.contentAttributes,
  () => props.mensagem?.inboxId
);

const clicavel = computed(() => !props.solta && !props.inerte);
const naoConferida = computed(() => Boolean(props.solta?.naoConferida));
const doCliente = computed(() =>
  props.solta
    ? !props.solta.daEmpresa
    : props.mensagem?.messageType === MESSAGE_TYPES.INCOMING
);

const FAIXA = {
  neutra: 'border-s-[#8696A0]',
  cliente: 'border-s-[#5E44D8] dark:border-s-[#B3A1FF]',
  empresa: 'border-s-[#1A6B42] dark:border-s-[#6FD07E]',
};
const faixa = computed(() => {
  if (naoConferida.value) return FAIXA.neutra;
  return doCliente.value ? FAIXA.cliente : FAIXA.empresa;
});

// Sem nome (sistema, robô sem cadastro), a citação fica só com o texto. Na solta, a
// empresa é "Você", como o app mostra a mensagem do próprio número. A não conferida
// fica sem nome. Mandada pelo celular numa caixa WAHA (#1941): quem atendia na hora, nunca o
// remetente, que é o dono da chave de conexão; sem ninguém atribuído, "Você". Com a chave
// `eco_do_whatsapp_sem_autor` (#4025), o eco de qualquer caixa de WhatsApp mostra a origem.
const nomeDaMensagem = computed(() => {
  if (eco.mostraOrigem.value) {
    return t('CONVERSA_CANAL.ECO_DO_CELULAR.ENVIADA_PELO_WHATSAPP');
  }
  if (eco.ehEco.value && ehDoConector(props.mensagem.inboxId)) {
    return eco.nomeDoAutor.value || t('CONVERSA_CANAL.CITACAO.VOCE');
  }
  return props.mensagem?.sender?.name || '';
});
const nome = computed(() => {
  if (!props.solta) return nomeDaMensagem.value;
  if (naoConferida.value) return '';
  if (props.solta.daEmpresa && props.solta.doCelular && eco.semAutor.value) {
    return t('CONVERSA_CANAL.ECO_DO_CELULAR.ENVIADA_PELO_WHATSAPP');
  }
  return props.solta.daEmpresa
    ? t('CONVERSA_CANAL.CITACAO.VOCE')
    : props.nomeDoCliente;
});
// Ícone do anexo citado ("📷 Foto"), na solta e na desta conversa.
const icone = computed(() =>
  props.solta
    ? ICONES_DO_ANEXO[props.solta.anexo] || ''
    : iconeDoAnexoCitado(props.mensagem)
);

// O trecho que veio do aparelho é o que o WhatsApp mostrou (#1740): formatação do app. Numa
// caixa WAHA, a citada achada noutra conversa traz o texto gravado (#1732): o do cliente e o
// do celular, pelo conector; o do painel e o do robô misturam os dois jeitos.
const formatoDaSolta = computed(() => {
  if (naoConferida.value || !ehDoConector(props.inboxId)) return FORMATOS.APP;
  const doAparelho = doCliente.value || props.solta.doCelular;
  return doAparelho ? FORMATOS.CONECTOR : FORMATOS.ROBO;
});

const previaDaSolta = computed(() => {
  const { anexo } = props.solta;
  // O trecho não conferido veio do aparelho, sem a linha do conector: fica como está.
  const texto = naoConferida.value
    ? props.solta.texto
    : textoDoGrupo(
        {
          messageType: doCliente.value
            ? MESSAGE_TYPES.INCOMING
            : MESSAGE_TYPES.OUTGOING,
          inboxId: props.inboxId,
          contentAttributes: {
            externalEcho: props.solta.doCelular,
            whatsappMentions: props.solta.marcacoes,
          },
        },
        props.solta.texto
      );
  if (texto) return formatarNoFormato(texto, formatoDaSolta.value);
  if (anexo) return t(NOMES_DO_ANEXO[anexo]);
  return t('CONVERSA_CANAL.CITACAO.SEM_TEXTO');
});

// Tira os links da prévia e mantém o texto e a formatação (negrito, itálico).
const previaSemLinks = computed(() => {
  const html = props.solta ? previaDaSolta.value : props.previa;
  if (!html) return '';
  const documento = new DOMParser().parseFromString(html, 'text/html');
  documento.body
    .querySelectorAll('a')
    .forEach(link => link.replaceWith(...link.childNodes));
  return documento.body.innerHTML;
});
const foto = computed(() => miniaturaDoAnexoCitado(props.mensagem));

const ir = () => {
  if (clicavel.value) emit('ir');
};
</script>

<template>
  <div
    :role="clicavel ? 'button' : undefined"
    :tabindex="clicavel ? 0 : undefined"
    class="flex w-full min-w-0 mb-1 overflow-hidden text-start rounded-[7.5px] border-s-4 bg-[#000]/[0.05] dark:bg-[#000]/20"
    :class="[faixa, clicavel ? 'cursor-pointer' : '']"
    :data-citacao-solta="solta ? '' : undefined"
    @click="ir"
    @keydown.enter.prevent="ir"
    @keydown.space.prevent="ir"
  >
    <span class="flex-1 min-w-0 px-2 py-1.5">
      <span
        v-if="nome"
        class="block text-[12.8px] leading-[20px] font-medium truncate"
        :class="
          doCliente
            ? 'text-[#5E44D8] dark:text-[#B3A1FF]'
            : 'text-[#1A6B42] dark:text-[#6FD07E]'
        "
      >
        {{ nome }}
      </span>
      <span
        class="flex items-start gap-1 text-[13px] leading-[18px] text-[#666666] dark:text-[#B5C2BC]"
      >
        <span
          v-if="icone"
          class="size-4 mt-px shrink-0"
          :class="icone"
          aria-hidden="true"
        />
        <span
          v-dompurify-html="previaSemLinks"
          class="min-w-0 line-clamp-3 [&_p]:m-0"
        />
      </span>
      <span
        v-if="solta?.outraConversa"
        class="block text-[12px] leading-[16px] italic text-[#666666] dark:text-[#B5C2BC]"
        data-citacao-de-outra-conversa
      >
        {{ t('CONVERSA_CANAL.CITACAO.OUTRA_CONVERSA') }}
      </span>
      <span
        v-if="naoConferida"
        class="block text-[12px] leading-[16px] italic text-[#666666] dark:text-[#B5C2BC]"
        data-citacao-nao-conferida
      >
        {{ t('CONVERSA_CANAL.CITACAO.NAO_CONFERIDA') }}
      </span>
    </span>
    <img
      v-if="foto"
      :src="foto"
      alt=""
      class="size-[60px] object-cover shrink-0"
    />
  </div>
</template>
