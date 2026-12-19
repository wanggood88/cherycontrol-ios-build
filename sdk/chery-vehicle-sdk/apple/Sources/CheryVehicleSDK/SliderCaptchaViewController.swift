#if canImport(UIKit) && canImport(WebKit)
import UIKit
import WebKit

public enum SliderPresentation:Sendable {case lightweight,official}
private final class SliderLocalScheme:NSObject,WKURLSchemeHandler {
  static let source=URL(string:"chery-captcha://local/slider.html")!
  private let data:Data
  init(html:String){data=Data(html.utf8)}
  func webView(_ webView:WKWebView,start task:WKURLSchemeTask){guard task.request.url==Self.source else{task.didFailWithError(URLError(.badURL));return};task.didReceive(URLResponse(url:Self.source,mimeType:"text/html",expectedContentLength:data.count,textEncodingName:"utf-8"));task.didReceive(data);task.didFinish()}
  func webView(_ webView:WKWebView,stop task:WKURLSchemeTask){}
}
/// Ready-to-present manual slider UI. It never sends SMS or reads app credentials.
@MainActor public final class SliderCaptchaViewController:UIViewController,WKScriptMessageHandler,WKNavigationDelegate,UIAdaptivePresentationControllerDelegate {
  private let presentation:SliderPresentation
  private let session:SliderSession
  private var completion:((Result<SliderSession,Error>)->Void)?
  private var web:WKWebView?
  private var timeout:Timer?
  public init(session:SliderSession,presentation:SliderPresentation = .lightweight,completion:@escaping(Result<SliderSession,Error>)->Void){self.session=session;self.presentation=presentation;self.completion=completion;super.init(nibName:nil,bundle:nil);title="安全验证";modalPresentationStyle=UIDevice.current.userInterfaceIdiom == .pad ? .formSheet : .pageSheet;preferredContentSize=CGSize(width:420,height:680)}
  @available(*,unavailable) required init?(coder:NSCoder){fatalError("Use init(session:completion:)")}
  public override func viewDidLoad(){
    super.viewDidLoad();view.backgroundColor = .systemGroupedBackground
    if let sheet=sheetPresentationController {sheet.detents=[.large()];sheet.preferredCornerRadius=28}
    let config=WKWebViewConfiguration();config.websiteDataStore = .nonPersistent();config.preferences.javaScriptCanOpenWindowsAutomatically=false
    let url:URL
    if presentation == .lightweight {
      do{let page=try session.prepareLightweight(sourceURL:SliderLocalScheme.source);config.setURLSchemeHandler(SliderLocalScheme(html:page["html"].text),forURLScheme:"chery-captcha");url=SliderLocalScheme.source}
      catch{finish(.failure(error));return}
    }else{guard let official=URL(string:session.descriptor()["url"].text) else{finish(.failure(SliderVerificationError.invalidInput));return};url=official}
    let script="""
    if(window.top===window){Object.defineProperty(window,'spBridge',{value:{postMessage:function(message){window.webkit.messageHandlers.cherySlider.postMessage(String(message));}},configurable:false});}
    """
    config.userContentController.addUserScript(WKUserScript(source:script,injectionTime:.atDocumentStart,forMainFrameOnly:true));config.userContentController.add(self,name:"cherySlider")
    let web=WKWebView(frame:.zero,configuration:config);self.web=web;web.navigationDelegate=self;web.translatesAutoresizingMaskIntoConstraints=false;view.addSubview(web)
    web.isOpaque=false;web.backgroundColor = .clear;web.scrollView.backgroundColor = .clear;web.scrollView.bounces=false
    let header=UIView();header.translatesAutoresizingMaskIntoConstraints=false;view.addSubview(header)
    let heading=UILabel();heading.text="安全验证";heading.font = .preferredFont(forTextStyle:.headline);heading.adjustsFontForContentSizeCategory=true
    let subtitle=UILabel();subtitle.text="完成验证后继续";subtitle.font = .preferredFont(forTextStyle:.caption1);subtitle.textColor = .secondaryLabel;subtitle.adjustsFontForContentSizeCategory=true
    let labels=UIStackView(arrangedSubviews:[heading,subtitle]);labels.axis = .vertical;labels.spacing=4;labels.translatesAutoresizingMaskIntoConstraints=false;header.addSubview(labels)
    let cancel=UIButton(type:.system);cancel.setImage(UIImage(systemName:"xmark",withConfiguration:UIImage.SymbolConfiguration(pointSize:14,weight:.semibold)),for:.normal);cancel.tintColor = .secondaryLabel;cancel.backgroundColor = .tertiarySystemFill;cancel.layer.cornerRadius=22;cancel.accessibilityLabel="取消验证";cancel.addTarget(self,action:#selector(cancelVerification),for:.touchUpInside);cancel.translatesAutoresizingMaskIntoConstraints=false;header.addSubview(cancel)
    let preferredHeaderHeight=header.heightAnchor.constraint(equalToConstant:76);preferredHeaderHeight.priority = .defaultHigh;preferredHeaderHeight.isActive=true
    NSLayoutConstraint.activate([header.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),header.leadingAnchor.constraint(equalTo:view.leadingAnchor),header.trailingAnchor.constraint(equalTo:view.trailingAnchor),header.heightAnchor.constraint(greaterThanOrEqualToConstant:72),labels.leadingAnchor.constraint(equalTo:header.leadingAnchor,constant:24),labels.centerYAnchor.constraint(equalTo:header.centerYAnchor),labels.topAnchor.constraint(greaterThanOrEqualTo:header.topAnchor,constant:14),labels.bottomAnchor.constraint(lessThanOrEqualTo:header.bottomAnchor,constant:-14),labels.trailingAnchor.constraint(lessThanOrEqualTo:cancel.leadingAnchor,constant:-12),cancel.centerYAnchor.constraint(equalTo:header.centerYAnchor),cancel.trailingAnchor.constraint(equalTo:header.trailingAnchor,constant:-16),cancel.widthAnchor.constraint(equalToConstant:44),cancel.heightAnchor.constraint(equalToConstant:44),web.topAnchor.constraint(equalTo:header.bottomAnchor),web.leadingAnchor.constraint(equalTo:view.leadingAnchor),web.trailingAnchor.constraint(equalTo:view.trailingAnchor),web.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor)])
    web.load(URLRequest(url:url));timeout=Timer.scheduledTimer(withTimeInterval:300,repeats:false){[weak self]_ in Task{@MainActor in guard let self else{return};self.session.cancel();self.finish(.failure(SliderVerificationError.invalidState))}}
  }
  public override func viewDidAppear(_ animated:Bool){super.viewDidAppear(animated);presentationController?.delegate=self}
  public override func viewDidDisappear(_ animated:Bool){super.viewDidDisappear(animated);if isBeingDismissed || isMovingFromParent || navigationController?.isBeingDismissed==true {cancelVerification()}}
  @objc public func cancelVerification(){guard completion != nil else{return};session.cancel();finish(.failure(SliderVerificationError.invalidState))}
  public func presentationControllerDidDismiss(_ presentationController:UIPresentationController){cancelVerification()}
  public func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage){
    guard completion != nil,message.name=="cherySlider",message.frameInfo.isMainFrame,let url=message.frameInfo.request.url,let text=message.body as? String else{return}
    if presentation == .lightweight {guard url==SliderLocalScheme.source else{return}}
    else{guard message.frameInfo.securityOrigin.protocol=="https",message.frameInfo.securityOrigin.host.lowercased()=="hybrid-sapp.chery.cn" else{return}}
    do{let result=try session.acceptMessage(text,sourceURL:url);if result=="verified"{finish(.success(session))}else if result=="cancelled"{finish(.failure(SliderVerificationError.invalidState))}}
    catch{session.cancel();finish(.failure(error))}
  }
  public func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
    if action.targetFrame?.isMainFrame==false {decisionHandler(action.request.url?.scheme=="https" ? .allow:.cancel);return}
    if presentation == .lightweight {decisionHandler(action.request.url==SliderLocalScheme.source ? .allow:.cancel);return}
    guard let u=action.request.url,let c=URLComponents(url:u,resolvingAgainstBaseURL:false),c.scheme=="https",c.host?.lowercased()=="hybrid-sapp.chery.cn",c.path=="/pages/switch/indexTX",c.user==nil,c.password==nil,c.port==nil || c.port==443 else{decisionHandler(.cancel);return};decisionHandler(.allow)
  }
  public func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){session.cancel();finish(.failure(error))}
  private func finish(_ result:Result<SliderSession,Error>){guard let callback=completion else{return};completion=nil;timeout?.invalidate();timeout=nil;web?.stopLoading();web?.configuration.userContentController.removeScriptMessageHandler(forName:"cherySlider");web?.navigationDelegate=nil;callback(result);dismiss(animated:true)}
}
#if canImport(SwiftUI)
import SwiftUI
@available(iOS 15.0,*) public struct SliderCaptchaView:UIViewControllerRepresentable {
  public let presentation:SliderPresentation;public let session:SliderSession;public let completion:(Result<SliderSession,Error>)->Void
  public init(session:SliderSession,presentation:SliderPresentation = .lightweight,completion:@escaping(Result<SliderSession,Error>)->Void){self.session=session;self.presentation=presentation;self.completion=completion}
  public func makeUIViewController(context:Context)->SliderCaptchaViewController{SliderCaptchaViewController(session:session,presentation:presentation,completion:completion)}
  public func updateUIViewController(_ controller:SliderCaptchaViewController,context:Context){}
  public static func dismantleUIViewController(_ controller:SliderCaptchaViewController,coordinator:()){controller.cancelVerification()}
}
#endif
#endif
