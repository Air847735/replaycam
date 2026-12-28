/**
 * @OnlyCurrentDoc
 */

/*
 * 「ReplayCam 問題回饋」這份 Google 表單的全部文字與設定。
 *
 * 表單在 2026-12-28 照這一份做好並發布了，App 用的連結在 ReplayCam/Settings/Feedback.swift。
 * 在 Google 上改了文字或設定，這裡也跟著改，兩邊才會一樣。
 *
 * 這也是一支 Google Apps Script。表單不見了、要重做一份的時候：
 *
 * 1. 用中心的 Google 帳號打開 https://forms.new ，會開一份空白表單。
 * 2. 按右上角的「⋮」→「Apps Script」，把裡面原本的字全部刪掉，貼上這一整份。
 * 3. 按「儲存」（磁碟圖示），再按「執行」。第一次會問權限，只會用到這一份表單。
 * 4. 回到表單，重新整理，題目就都在了。
 * 5. 「設定」→「簡報」，打開「停用所有作答者的自動儲存功能」。不打開的話，表單上會多一行
 *    「登入 Google 即可儲存進度」，看起來像是要登入才能填。
 * 6. 按上方的「自訂主題」（調色盤圖示）：「頁首」選擇圖片，上傳 header.png；再在「顏色」新增
 *    自訂顏色 0A57A4（放圖片會自動換顏色，所以先放圖），背景選最淺的那一個。
 * 7. 按「發布」，作答者要是「知道連結的使用者」，不是「僅限國家運動科學中心」。
 * 8. 新表單的連結和「裝置資料」的編號都不一樣，要換到 Feedback.swift 裡，再出一版 App。
 *    編號：「⋮」→「預先填寫表單」，在「裝置資料」隨便填幾個字、取得連結，裡面的「entry.數字」就是。
 *
 * 這支程式只有檢查過寫法，沒有真的在 Google 上跑過（那一份表單是用手做的）。
 * 已經有題目、或有人填過的表單，不會被改到。
 */
function fillForm() {
  const form = FormApp.getActiveForm();
  if (!form) {
    throw new Error('找不到表單。請從表單右上角的「⋮ → Apps Script」打開這裡，再執行一次。');
  }
  // 新的空白表單裡，本來就有一題「未命名的問題」。
  if (form.getItems().length > 1 || form.getResponses().length > 0) {
    throw new Error('這份表單已經有內容了，沒有做任何改動。請另外開一份空白表單。');
  }
  form.getItems().forEach(item => form.deleteItem(item));

  form.setTitle('ReplayCam 問題回饋')
    .setDescription(
      // 先說不用登入：很多人看到是 Google 的頁面，會以為要登入才能填。
      '遇到問題，或想要新功能，都可以告訴我們。不用登入 Google，填完前兩題就能送出。\n\n' +
      '您填的內容會存在 Google 表單裡，由國家運動科學中心用來改進 ReplayCam。')
    .setConfirmationMessage(
      '收到了，謝謝您！\n\n有留 Email 的話，需要時我們會寫信給您。現在可以關掉這一頁。');

  form.setCollectEmail(false)            // 打開的話，Email 會變成一定要填
    .setLimitOneResponsePerUser(false)   // 打開的話，要登入 Google 才能填
    .setPublishingSummary(false)         // 打開的話，每個人都看得到別人填了什麼
    .setShowLinkToRespondAgain(false)    // 從那裡再填一次，裝置資料會是空的；要再填就從 App 打開
    .setAllowResponseEdits(false)
    .setProgressBar(false);

  form.addMultipleChoiceItem()
    .setTitle('跟哪個部分有關？')
    .setChoiceValues([
      '拍攝、延遲畫面',
      '回放、儲存影片',
      '片段庫、播放影片',
      '骨架分析、匯入影片',
      '想要新功能',
      '其他（例如閃退、打不開）',
    ])
    .setRequired(true);

  form.addParagraphTextItem()
    .setTitle('發生了什麼事？或想要什麼功能？')
    .setHelpText(
      '遇到問題：寫下做了什麼、看到什麼。跟某支影片有關的話，也寫一下大約幾點錄的。\n' +
      '想要新功能：寫下想做到什麼、什麼時候會用到。')
    .setRequired(true);

  form.addMultipleChoiceItem()
    .setTitle('這個問題多常發生？')
    .setHelpText('想要新功能的話，這題不用填。')
    .setChoiceValues(['每次都會', '有時候會', '只發生過一次']);

  form.addTextItem()
    .setTitle('您的 Email')
    .setHelpText(
      '歡迎留下 Email，讓我們可以回覆您，需要時也能請您補充截圖或影片。不方便提供的話，也可以直接送出。\n' +
      'Email 只用來處理這次的回饋。如需查詢、更正或刪除，請寫信到 service@tiss.org.tw。')
    .setValidation(FormApp.createTextValidation()
      .setHelpText('Email 好像打錯了，請再看一次。')
      .requireTextIsEmail()
      .build());

  // App 打開表單時會把資料填進這一題，所以之後可以改字，但不要刪掉重做。
  form.addParagraphTextItem()
    .setTitle('裝置資料')
    .setHelpText(
      '從 ReplayCam 打開時會自動填好，幫我們更快找到原因。裡面沒有影片，也沒有片段的名稱，不想提供的可以刪掉。\n' +
      '沒有自動填的話，可以寫手機型號和系統版本。');
}
